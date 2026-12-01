# Resolved mxcli bugs — archived 2026-12-01

Entries retested on 2026-12-01 against mxcli **v0.33.1** on Mendix **11.12.0** (Linux, a
scaffolded test project; every build verdict from `mx check` or `docker check` on that project).
The retest covered 68 priority entries: 53 are archived here, the other 15 stay in
[mxcli-bugs.md](mxcli-bugs.md) with a "Retested 2026-12-01" line because a gap or a changed
behaviour remains. Each archived entry carries the retest's evidence line and note under its heading.

Version attribution: "FIXED on v0.33.1" means the probe passed on v0.33.1; the fixing release is
not bisected (earlier retests, where present, are in each entry's own banners). Sub-cases the
retest did not exercise are named in each entry's note, not claimed.

---

## BUG-DRAFT-association-owner-ignored: `create or modify association … owner Both` reports "Modified" and leaves the owner unchanged (2026-09-27)

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: create or modify association ... owner Both; describe association -> 'owner Both;' persisted. Note: Flip FROM/TO not tested here (separate entry).

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: `owner Both` persists (`describe`: `owner Both;`). Flipping FROM/TO is still a no-op: BUG-DRAFT-association-flip-direction-noop. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

> **NOT YET FILED.**

**Discovered:** 2026-09-27, on an existing-app change project, while making a one-to-one association navigable from both ends.
**Reproducible:** yes, on a scratch copy. **mxcli version:** v0.23.0. **Mendix:** 11.12.2.

**What happens.** You run `create or modify association UserGroups.GuestGroup_App … owner Both;` on an existing association whose owner is Default. It prints `Modified`, but `DESCRIBE ASSOCIATION` still shows owner Default. The owner change is dropped without a message. That is a silent no-op, the same class as `BUG-DRAFT-partial-revoke-association-noop`.

**Why the obvious workaround is worse.** `drop association` followed by `create association … owner Both` does set the owner, but it mints a **new association ID**:
- existing database links are lost;
- every access rule's member right on that association resets to None (the entity's ReadWrite/ReadOnly rights were lost);
- across modules it gives CE0066 (`BUG-DRAFT-association-owner-both-cross-module-ce0066`).

**Workaround (proven on a scratch copy, `mx check` 0 errors):** patch the association unit in place in the MPR (SQLite `Unit` table, BSON `Contents`):
1. Flip `Owner` to `Both`, keeping the same ID.
2. Append a `DomainModels$MemberAccess` (None) for the association to every access rule of the other entity.
3. Recompute `ContentsHash` (base64 of the sha256 of `Contents`).

Do this on a snapshot, never on the only copy. If you don't want to patch, stay with owner Default and a 1-* convention. That is what the project did.

**Expected:** `create or modify` applies the owner. If it cannot, it refuses with an error that names the limitation.

---

## BUG-DRAFT-check-references-misses-same-script-queue: `mxcli check --references` reports a queue created earlier in the same script as "task queue not found" (2026-09-27)

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: check s5.mdl --references (create task queue + call microflow ... in queue same script) -> 'All references valid', Check passed, exit 0. Note: First attempt failed only on my own MDL088 (queued flow had a return type).

> **Upstream status 2026-10-30 (from the mxcli changelog/source; not yet retested):** FIXED in v0.25.0 (ako/mxcli#906: a queue the script creates earlier satisfies a later `in queue`). Retest, then archive.

> **NOT YET FILED.**

**Discovered:** 2026-09-27, on an existing-app change project, while moving a batch job onto a new task queue.
**Reproducible:** yes. **mxcli version:** v0.23.0. **Mendix:** 11.12.2.

**What happens.** You have a script that runs `create or modify queue M.Q ...;` and later `call microflow M.X(...) in queue M.Q;`. `check --references` fails with `task queue not found: M.Q (referenced by in queue)`. The checker says "references to objects created within the script are skipped", but queues are not skipped. `exec` of the same script on a scratch copy works, and mxbuild is clean.

**Expected:** a queue created earlier in the script counts as existing, the same way entities and microflows do.

**Workaround:** put the `create queue` in its own script and exec it first. The second script then passes `check --references`.

**Why it matters for the toolkit.** `exec.sh` refuses a script that fails check, so the single-script form never reaches the model. It costs one extra exec-and-gate cycle, about 5 minutes on a large model.

---

## BUG-DRAFT-nested-aggregate-over-filter: `COUNT(FILTER(...))` writes an Aggregate activity with no List, passing `check` and failing the build with CE0012 (2026-09-15)

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: check: $n = count(filter(...)) -> 'refused under mdl 1' exit 1; mdl 0 form -> MDL-LISTOP02 error. Note: Refused rather than lowered; refused in both mdl 0 and mdl 1.

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: `COUNT(FILTER(...))` is refused under `mdl 1;`. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

> **Upstream status 2026-10-30 (from the mxcli changelog/source; not yet retested):** FIXED in v0.23.0 (mendixlabs/mxcli#1101: a list operation nested in another is now refused, MDL-LISTOP02). Retest, then archive.

> **FILED UPSTREAM 2026-09-15 — https://github.com/mendixlabs/mxcli/issues/1101**

**Discovered:** 2026-09-15, same session and scaffold as the entry above.
**Reproducible:** yes, minimal A/B with a working control.
**mxcli version:** `v0.22.0-15-g7b42100d`. **Mendix:** 11.13.0.

An aggregate applied directly to a list-operation result is accepted by the grammar and by
`check`, written by `exec`, and rejected by mxbuild because the inner list never gets wired into
the Aggregate activity's `List` property:

```
-- check: passed.  exec: "Created microflow".  native: CE0012.
$n = COUNT(FILTER($reqs, $currentObject/Status = Probe.ENUM_Status.Approved));
```

→ `[error] [CE0012] "The ‘List’ property is required." at Aggregate list activity 'Count'`

**Control — the same logic split across two variables builds at 0 errors:**

```
$approved = FILTER($reqs, $currentObject/Status = Probe.ENUM_Status.Approved);
$n = COUNT($approved);
```

One error per nested aggregate: a microflow with three such expressions produced exactly three
CE0012s, one per `Count` activity, all naming the same missing property.

**Impact.** `FILTER`/`COUNT` is the ordinary way to answer "how many of these match", and the
nested spelling is the one an author (or an LLM) writes first because it reads like every other
language. It is silently unbuildable. **Workaround: never nest an aggregate over a list
operation — assign the list operation to its own variable first.**

**Fix:** either lower the nested form correctly (materialise the inner list into an implicit
variable and point the Aggregate's `List` at it), or refuse it at `check` time with a rule that
names the two-variable rewrite. Refusing is acceptable and far better than the current silence;
a build error that names a BSON property the author never wrote is not diagnosable from the MDL.

---

## BUG-DRAFT-system-enumerations-undiscoverable: `System` enumerations are invisible to `show` and `describe`, so their valid values cannot be found before the build rejects them (2026-09-15)

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: show enumerations in System -> 16 incl. WorkflowActivityType (16 values); describe enumeration System.WorkflowActivityType lists values. Note: search 'WorkflowActivityType' returns source matches.

> **Upstream status 2026-10-30 (from the mxcli changelog/source; not yet retested):** FIXED in v0.23.0 (mendixlabs/mxcli#1102: System module enumerations are readable). Retest, then archive.

> **FILED UPSTREAM 2026-09-15 — https://github.com/mendixlabs/mxcli/issues/1102**

**Discovered:** 2026-09-15, during the v0.22.0 workflow retest.
**Reproducible:** yes, on any scaffold.
**mxcli version:** `v0.22.0-15-g7b42100d`. **Mendix:** 11.13.0.

`describe entity System.WorkflowActivityRecord` happily prints attributes typed against System
enumerations:

```
ActivityType: Enumeration(System.WorkflowActivityType),
State:        Enumeration(System.WorkflowActivityExecutionState),
```

But neither enumeration can be inspected:

```
$ mxcli -p app.mpr describe enumeration System.WorkflowActivityType
Error: enumeration not found: System.WorkflowActivityType

$ mxcli -p app.mpr show enumerations          # 8 listed, none from System
$ mxcli -p app.mpr search "WorkflowActivityType"
No matches found.
```

So there is **no way through mxcli to learn the valid values**, and a reasonable guess is only
caught by the native build:

```
[error] [CE1613] "The selected enumeration value
  'System.WorkflowActivityExecutionState.Finished' no longer exists."
```

**Impact.** Any MDL that branches on a System enumeration — workflow activity state, user-task
completion type, and anything else the platform models as an enum — has to be written by
guess-and-build. This is the same "mxcli can read the model but will not tell you" gap as
BUG-125 (`check --references` cannot resolve enumerations in an attribute declaration), from the
other direction.

**Fix:** include System-module enumerations in `show enumerations` / `describe enumeration`
(read-only is fine — nobody needs to write them), and let `search` index them. Failing that, have
CE1613's MDL-side rule list the values that do exist.

---

## BUG-DRAFT-xpath-system-member-case: an XPath system member written in the wrong case (`[CreatedDate >= $Since]`) passes `check --references` and fails the build with CE0161 (2026-09-27)

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: check --references on [CreatedDate >= $since] -> 'names "CreatedDate"... spelled createdDate' exit 1. Note: Refused at check.

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: the wrong-case system member is refused at `check`. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

> **Upstream status 2026-10-30 (from the mxcli changelog/source; not yet retested):** FIXED in v0.25.0 (a member the entity lacks, including `CreatedDate` for `createdDate`, is a reference error). Retest, then archive.

> **NOT YET FILED.** Upstream draft kept with the project's harvest.

**Discovered:** 2026-09-27, on an existing-app change project, while retrieving the guests added in one batch.
**Reproducible:** yes, on a scratch copy. **mxcli version:** v0.23.0. **Mendix:** 11.12.2.

**What happens.**

```
retrieve $G from UserGroups.Guest where [CreatedDate >= $Since];   -- WRONG
```

- `mxcli check --references` → `Check passed!`
- exec, then `mx check` → `[CE0161] "Error(s) in XPath constraint." at Retrieve object(s) activity`

In XPath the system members are lowercase: `createdDate`, `changedDate`, `owner`, `changedBy`.
The checker does not match their case, so the capitalised form passes it and fails only at the build.

**Fix:** `[createdDate >= $Since]`, which built with 0 errors. The same applies to the other three members.

**Not this bug (works as designed):** `[Assoc = empty]` on an association is caught by `check` as MDL047, with a `not(Assoc/Target)` hint.

**Expected:** `check --references` rejects a system member in the wrong case, the same way it rejects an unknown attribute.

---

## BUG-08: `ALTER PAGE REPLACE widgetName WITH { widgetName }` fails with duplicate name

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: alter page replace btn with {same name} and replace lg1 with {lg1 + reused child names}: 'Altered page' then 'Unchanged page' on rerun; mx check 0 errors.

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: REPLACE with the same name and with a reused child name both print `Altered page` and re-run cleanly. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

**Severity:** Low — easy to work around once known  
**Reproducible:** Yes  
**Mendix version:** 11.10.0  
**mxcli version when found:** pre-v0.13.0 (exact unrecorded)  
**Retested on v0.13.0:** No

### Steps to reproduce
Run `ALTER PAGE Module.Page { REPLACE myWidget WITH { dynamictext myWidget (...) } }`
(replacement widget uses the same name as the widget being replaced)

### Expected behavior
Old widget is replaced in-place; same name is preserved.

### Actual behavior
Error: `duplicate widget name 'myWidget': widget names must be unique within a page`

### Root cause
mxcli builds the replacement widget first (creating a second `myWidget`), then removes
the original. The duplicate-name check fires before removal completes.

### Workaround
Always use a **different name** in the replacement widget body:
```mdl
ALTER PAGE Module.Page {
  REPLACE oldWidgetName WITH {
    dynamictext newWidgetName (Content: 'Fixed Text')
  }
}
```
The old widget (and its name) is dropped; the new widget takes its place in the layout.

**Discovered:** 2026-05-21, an OS 11 reference migration script 34 (fixing CE0720 on lblHdrAction).

### Retest on v0.24.0 (2026-09-27) — still open, and wider than above

Found on a card-disbursement requirements-driven build (Mendix 11.13.0), `alter page` and
`alter layout`. The whole replacement subtree is built while the old widget and **its children**
still hold their names, so renaming only the replaced widget does not help: any **child** name the
replacement reuses collides. The natural case, the same grid with one column added, fails on
`duplicate widget name txtSearchGlyph` (a glyph nested in the grid). A script that ran once
therefore fails on its second run, so a `REPLACE` hook in a re-runnable script is never safe.

**Workaround that re-runs:** `drop widget X;` then `insert into <parent> { … }` (or `insert after
<sibling>`) in the same `alter page`, anchored on a widget the owning script never renames. It
passed `mx check` and ran twice on a probe and twice on the model. A grid whose `DATABASE` source
changes goes the same route (`SET DataSource` cannot write that form, see BUG-11).

---

## BUG-14: `ALTER PAGE DROP + INSERT BEFORE` with MICROFLOW action corrupts page BSON

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: alter page drop btnSomething + insert before btnSibling {actionbutton ... MICROFLOW}: Altered page; mx check 0 errors, no crash.

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: DROP + INSERT BEFORE with a microflow-action button: `mx check` 0 errors, no crash. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

> **NOT RETESTED this round (v0.21.0, 2026-09-14) — pre-v0.13.0 vintage; reproducing needs the specific DROP+INSERT-BEFORE-with-MICROFLOW-action fixture, which this round did not have time to build.** See [mxlabs-v0.21.0-retest-2026-09-14.md](mxlabs-v0.21.0-retest-2026-09-14.md).

**Severity:** High — MPR becomes unloadable by `mx` after execution  
**Reproducible:** Yes, consistently  
**Mendix version:** 11.10.0  
**mxcli version when found:** pre-v0.13.0 (exact unrecorded)  
**Retested on v0.13.0:** No — v0.13.0 fixed several page-authoring BSON issues; worth retesting before routing to SP  
**Discovered:** 2026-05-25, an OS 11 reference migration Script 56

### Steps to reproduce

```mdl
ALTER PAGE Module.PageName {
  DROP WIDGET btnSomething;
  INSERT BEFORE btnSibling {
    ACTIONBUTTON btnSomething (
      Caption: 'Next',
      Action: MICROFLOW Module.SomeMicroflow
    )
  }
};
```

### Expected behavior

Button is dropped and re-inserted with the microflow action wired correctly. `mx check` passes.

### Actual behavior

mxcli reports success and `DESCRIBE PAGE` shows the correct wiring. But `mx check` (mxbuild) crashes on MPR load with:

```
System.InvalidOperationException: Type Mendix.Modeler.WebUI.Forms.Widgets.FormCalls.LayoutCallArgument
does not contain a constructor with a parameter of type
Mendix.Modeler.WebUI.Forms.PageSettingss.PageSettings.
```

The page's `.mxunit` file has a `PageSettings`-typed object serialized into a `LayoutCallArgument` slot — the layout call BSON for the page is corrupted by the INSERT operation.

### Variants tested

All produce the same crash:
- `INSERT BEFORE` with `Action: MICROFLOW Module.MF(Param: $currentObject)`
- `INSERT BEFORE` with `Action: MICROFLOW Module.MF` (no params)
- `REPLACE oldBtn WITH { ACTIONBUTTON newBtn (Action: show_page Module.Page(Param: $currentObject)) }` — also crashes (BUG-14b: explicit page params in REPLACE also corrupt BSON)

### Root cause (inferred)

`ALTER PAGE INSERT` correctly writes the widget tree but corrupts the page's layout call arguments section in the `.mxunit` BSON — likely a wrong type discriminator or offset when serializing the action's microflow reference into an existing page structure.

### Workaround

Wire the button action manually in Studio Pro:
1. Open the page → click the button
2. Properties → On click → Call a microflow → select microflow → OK

### Does NOT affect

- `CREATE PAGE` / `CREATE OR MODIFY PAGE` — microflow actions written from scratch work correctly
- `ALTER PAGE SET caption/style/label` — scalar property changes work
- `ALTER PAGE DROP WIDGET` alone — no corruption

---

## BUG-25: `CREATE WORKFLOW` writes null ContentsBlob in SQLite — mx check crashes with InvalidCastException

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: create workflow (2 decisions + user task) -> show workflows lists it (5 activities); mx check 0 errors, loads fine. Note: MPR is v2 split format so null-blob not directly inspectable; load succeeds.

> **NOT RETESTED this round (v0.21.0, 2026-09-14) — needs direct SQLite/BSON unit inspection, not just `check`/`exec`/`docker check`, which this round's tooling did not set up.** See [mxlabs-v0.21.0-retest-2026-09-14.md](mxlabs-v0.21.0-retest-2026-09-14.md).

**Severity:** Critical — workflow unit is unusable; mx check crashes on project load  
**Reproducible:** Yes, consistently  
**Mendix version:** 11.12.1 Beta  
**mxcli version when found:** v0.16.0  
**Discovered:** 2026-07-24, a PLM parts-flow project Phase 3c (script 09g)

### Symptom

`CREATE WORKFLOW` reports success. `SHOW WORKFLOWS` returns 0 workflows. mx check crashes:

```
System.InvalidCastException: Unable to cast object of type 'System.DBNull' to type 'System.Byte[]'.
  at MprV1UnitRepository.GetUnitContents(...)
```

### Root cause

mxcli v0.16.0 inserts the workflow unit into the SQLite `Unit` table but writes a null `ContentsBlob`. For the split-format MPR (v2), the BSON should be written to `mprcontents/{uuid}.mxunit` with a null blob in SQLite. For the v1 format, the BSON goes in the blob. mxcli writes neither — the blob is null and no mxunit file is created. mx check's MPR loader casts the null blob to `byte[]` and crashes.

### Workaround

Create the workflow in Studio Pro:
1. Detach git first: `mv .git .git-bak`
2. Open SP → App Explorer → Right-click module → Add other → Workflow
3. Set the context entity, drag WF_ACT_* microflows onto canvas (SP auto-wires params on drop)
4. Save, close SP, reattach: `mv .git-bak .git`
5. Commit `.mpr` + `mprcontents/`

### Does NOT affect

- `ALTER WORKFLOW set display/description` — scalar updates work
- `ALTER WORKFLOW insert after ... call microflow` — inserts into existing workflow work (but WITH clause has separate bug, see BUG-24)

### STOP rule

Added to preflight rule 18: `CREATE WORKFLOW` — use Studio Pro, not MDL.

---

## BUG-75: a quoted attribute path used as a call-microflow argument value keeps its literal quotes in the compiled expression, causing native mxbuild CE0117 — invisible to `mxcli check`/`describe microflow`

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: call microflow MF_Sub("Nm" = $Order/"Name") and change ... = $Order/"Name": describe shows unquoted $Order/Name; mx check 0 errors.

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: `$Order/"Name"` as a call-microflow argument and in `change` builds at 0 errors. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

> **PARTIALLY RESOLVED in ≤v0.20.0 — verified 2026-08-31 for the call-argument form: `"P" = $Item/"StatusCode"` now builds at 0 errors. The BUG-77 create/change extension was not separately retested.** See [mxlabs-v0.20.0-retest-2026-08-31.md](mxlabs-v0.20.0-retest-2026-08-31.md).

**Project:** PROJECT-F, script 02 (CheckSystemStatus). **mxcli version:** same pinned build used for
BUG-70 through BUG-74.

**Symptom:** a call-microflow argument whose value is a quoted member-access expression —
`"Param" = $Var/"Attribute"` — round-trips cleanly through `mxcli check --references` and
`describe microflow` (both show it as valid, and `describe microflow` even prints it back with the
quotes intact as if that were normal MDL). But the quotes are NOT stripped when this specific
expression shape is compiled into the actual flow-graph node: the literal string `$Var/"Attribute"`
(quote characters and all) lands in the call activity's argument expression, which is not valid
Mendix expression syntax (member access does not take a quoted attribute name — quotes denote a
string literal). Native mxbuild fails with `CE0117 "Error(s) in expression."` pointing at the call
activity. `mxcli check` never sees this because its reference/syntax validation does not compile
expressions to Mendix's actual expression grammar.

**Scope — confirmed NOT a general quoting problem:** the exact same quoted path
(`$Item/"StatusCode"`) used as a *create*/*change* statement's attribute value, or on the
right-hand side of a `set`/`if` condition, compiles fine — `describe microflow` shows the quotes
correctly stripped there. The defect is narrow: quoted member-access specifically as a
call-microflow **argument value**. Two independent repros in one build unit:
`"StatusCode" = $Item/"StatusCode"` (call to `SUB_EvaluateAvailability`) and
`"CallingApplication" = $Request/"CallingApplication"` (call to `GET_BR_ChekedSystemsApp`) — both
fixed by dropping the quotes on the attribute segment: `$Item/StatusCode`, `$Request/CallingApplication`.

**Workaround used in PROJECT-F:** when passing a member-access expression (`$Var/Attribute`) as a
call-microflow argument value, do not quote the attribute segment, even though this project's
general convention (CLAUDE.md) is to always quote identifiers. This is a second, narrower exception
to that convention, alongside the existing `textfilter (attributes: [...])` exception from the
BUG-41 refinement (2026-08-13 note in `archive-resolved-2026-08-06.md`) — that one is about a
*list of quoted 3-part identifiers*, this one is about a *quoted attribute segment inside a
member-access expression used as a call argument*. Different syntax position, same underlying
class of bug: mxcli's quote-stripping pass does not cover every place a quoted identifier can
legally appear in MDL.

**Detection:** only native `mx check` (or `mxbuild`) catches this — the BUG-60 rsync-scratch-copy
workaround is required to run it on Darwin. `mxcli check --references` and `describe microflow`
both give false confidence that the script is correct.

**Not yet isolated** in mxcli's Go source — not traced to the specific quote-stripping function
that misses this expression position. Whether it's limited to `call microflow`/`call nanoflow`
argument values specifically, or extends to other statement-argument positions not yet tried
(e.g. `call javascript action` params, `import from mapping` inputs), is unconfirmed — treat any
quoted member-access expression passed as a value into a call-style statement as suspect until
proven otherwise, and verify with native `mx check`, not `mxcli check`.

**Related:** same general family as BUG-41 (quoting round-trips through `mxcli check`/`describe`
but silently breaks native mxbuild) — that one was about a list of quoted identifiers in
`textfilter (attributes: [...])`, this one is about a quoted identifier inside a member-access
expression in a call argument. Both are reminders that "always quote identifiers" (this project's
default) has real, narrow exceptions that only a native `mx check` surfaces.

### Extension (confirmed 2026-08-20): the defect is general to any argument-list value and to page expression strings, not just call-microflow arguments

Well-evidenced, ready to file. Found on a second project while debugging a page-building script:

1. **`create (...)` argument lists**, not just `call microflow (...)` ones. `$Var/"Attribute"`
   as a value inside `create Module.Entity ("Attr" = $Var/"Other")` hits the identical CE0117.
2. **Quoted enum literals as argument values**, in either position: `"Module"."ENUM_X"."Value"`
   used as a call-microflow argument value or a create argument value also keeps literal quotes
   and fails the same way.
3. **The "safe precedent" trap:** quoted enum literals had been assumed universally safe because
   they'd been seen working cleanly elsewhere — but every one of those clean sightings was inside
   a call-microflow **parameter declaration list** (`$P: Enumeration("Module"."ENUM_X")`), never
   an **argument value**. Declaration-position quoting and argument-value-position quoting are
   different code paths in mxcli's compiler; one is safe, the other isn't. Don't generalize
   "safe" from one syntactic position to another that merely looks similar.

**Revised general rule:** inside any argument-list VALUE (call-microflow args or create args),
never use a quoted qualified path — not for member access, not for enum literals. Use the fully
unquoted dotted form: `Module.Entity.Attribute`, `Module.ENUM_X.Value`, `$Var/Attribute`. Quoting
stays necessary (and safe) for: DDL identifiers, `set`/`declare` RHS, `if` conditions,
`retrieve ... where` clauses, and call-microflow *parameter declarations*.

**Confirmed reproduction (positions 1–2):**
1. Create any persistent entity `Mod.Foo` with a String attribute `Bar` and an enumeration
   `Mod.ENUM_X` with at least one value.
2. Write a microflow containing either `$Item = create Mod.Foo ("Bar" = $Other/"Bar");` or
   `$Result = call microflow Mod.SUB_Do ("Bar" = $Other/"Bar");` (substitute
   `"Mod"."ENUM_X"."SomeValue"` for the quoted member-access to hit variant 2).
3. `mxcli check --references` → 0 errors. `mxcli exec` → succeeds, `describe microflow`
   round-trips the quotes without complaint.
4. Native check (`mxcli docker build`, or `mx check` with the matching `--mxbuild-path`) →
   **fails with CE0117 "Error(s) in expression"** on the exact activity.
5. Fix: replace `$Other/"Bar"` with `$Other/Bar` (or the enum path with `Mod.ENUM_X.SomeValue`)
   and re-run step 4 → 0 errors.

**A third position — page-level dynamic-class expression strings:** `DynamicClasses`/
`DynamicCellClass` properties on page widgets (dataview containers, DATAGRID columns) take an
expression string, and the same quoted-member-access / quoted-enum-path forms inside that string
trigger the identical CE0117 at native `mxbuild`, invisible to `mxcli check --references` in
exactly the same way:

```mdl
alter page Mod.Foo_Overview {
  SET DynamicCellClass = 'if ($currentObject/"BusState" = "Mod"."ENUM_BusState"."Error") then '
    + '"danger" else "plain" endif' ON "col1";
}
```

`mxcli check --references`: 0 errors. `mxcli exec`: succeeds (note: this exact `ALTER PAGE SET
DynamicCellClass` form fails for a *different* reason first on `DynamicCellClass` specifically —
see BUG-91 — so this quoting repro was actually confirmed while fixing pages via `create or
replace page` instead). Native `mx check`/`docker build`: **CE0117** on the page's dynamic-class
expression. Fix: same as always — `$currentObject/BusState` and `Mod.ENUM_BusState.Error`, fully
unquoted dotted form, no quotes anywhere in the expression string.

**Conclusion:** the defect is general to **any** expression-string compilation path in mxcli's
codegen, not specific to call/create argument lists — treat every expression string (page dynamic
classes, validation conditions, anywhere else a raw expression is embedded as a string literal) as
suspect until proven otherwise with a native build, not just `mxcli check`.

**Diagnostic method:** `mxcli check --references` and `describe microflow`/`describe page` cannot
detect this class of bug at all — only native `mx check` (via `--mxbuild-path "<Studio Pro
app>/Contents" --no-update-widgets`) surfaces it. To isolate which of several candidate fixes
actually resolves a given CE0117, use a scratch copy (`rsync -a --exclude='.git' <project>/
/tmp/<project>-scratch/`) and iterate `mxcli exec` + native `mx check` against the scratch `.mpr`
before touching the live one.

---

## BUG-108 (**SUPERSEDED BY BUG-76** — keep as an addendum, do not file separately): enumeration `DECISION` outcomes — mxcli accepts only the form that writes an unloadable `.mpr`, and rejects both forms Mendix accepts (CRITICAL)

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: workflow decision on enum with qualified outcomes 'ProbeMod.ENUM_St.Draft' + '' and 1 = 1 decision: exec ok, mx check 0 errors.

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: with BUG-76: the qualified `Module.Enum.Value` spelling is now the one `check` accepts, and it builds at 0 errors. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

> **Filed in ignorance of BUG-76, found immediately after.** BUG-76 (2026-08-13, re-confirmed
> on v0.18.0 and v0.20.0) already states the general defect: mxcli writes every `DECISION`
> outcome label as a raw string into a field that must hold an `EnumerationValueIdentifier`, so
> **every** decision corrupts — a `1 = 1` condition as surely as an enum attribute. This entry
> stands only as an addendum contributing two facts BUG-76 does not carry: (a) the enum-valued
> case has *no* writable spelling, because mxcli rejects both fully-qualified forms and accepts
> only the bare value that corrupts, so the defect is unavoidable rather than merely unguarded;
> (b) recovery is `DROP WORKFLOW` — mxcli can still read what mxbuild cannot load, verified back
> to a 0-error `mx check`. Merge both into the BUG-76 GitHub issue; do not open a second one.

**Severity:** Critical — silent project corruption; the `.mpr` cannot be opened afterwards
**mxcli version:** v0.20.0 (2026-08-28)
**Mendix version:** 11.14.0
**Discovered:** 2026-09-03, workflow construct probe on a blank scratch app
**Reproducible:** yes, 100%

The validator is inverted. Given `Probe.StatusEnum` with values `Draft`/`Sent`:

| Outcome value written | `mxcli check --references` | Result |
|---|---|---|
| `'Probe.StatusEnum.Draft'` (the form Mendix requires) | **rejected** — "is not a valid enumeration value identifier — MxBuild rejects outcome names with spaces or punctuation" | cannot be written |
| `'StatusEnum.Draft'` | **rejected**, same message | cannot be written |
| `'Draft'` (bare) | **Check passed!** | **corrupts the project** |

The bare form execs cleanly and `DESCRIBE WORKFLOW` reads it back happily. The native
toolchain then cannot load the file at all — this is a load failure, not a validation error,
so every downstream tool and Studio Pro itself is locked out:

```
ERROR: Mendix.Modeler.Storage.StorageLoadException: One or more invalid values were detected
while loading the project:
 - Enumeration value condition outcome in  has an invalid value '' for property Value.
   The text 'Draft' is not a valid EnumerationValueIdentifier.
   at Mendix.Modeler.Enumerations.EnumerationValueIdentifier.FromString(String text)
```

**Consequence:** an enumeration-based `DECISION` cannot be expressed in MDL at all on this
binary. Every available path either fails at check time or produces an unopenable project.

**Recovery:** `mxcli` can still *read* the corrupt model, so `DROP WORKFLOW <the workflow>`
repairs it in place — verified, the project returned to 0 errors. Do not restore from a
snapshot before trying the drop.

**Note for the fix:** the message "MxBuild rejects outcome names with spaces or punctuation"
is treating a fully-qualified enumeration value as a free-text outcome caption. Boolean and
free-text outcomes are unaffected; only the enumeration path is wrong.

---

## BUG-110: `DESCRIBE WORKFLOW` emits MDL it cannot re-parse when a targeting XPath contains quotes

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: describe workflow with targeting users xpath [System.UserRoles = '[%UserRole_User%]'] -> check of describe output passes; mx check 0 errors. Note: Annotation emit (MDL-WF04) not tested.

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: `describe workflow` output with a quoted targeting XPath re-parses. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

**Severity:** Medium — breaks the documented round-trip; an agent using DESCRIBE as ground truth gets un-executable output
**mxcli version:** v0.20.0 (2026-08-28)
**Mendix version:** 11.14.0
**Discovered:** 2026-09-03, workflow construct probe on a blank scratch app
**Reproducible:** yes, 100%

Written (correctly, with doubled quotes):

```sql
TARGETING XPATH '[System.UserRoles = ''[%UserRole_User%]'']'
```

`DESCRIBE WORKFLOW` emits it with the inner escaping dropped:

```
targeting users xpath '[System.UserRoles = '[%UserRole_User%]']'
```

Feeding that back to `mxcli check` fails:

```
- line 9:48 mismatched input '[%UserRole_User%]' expecting ';'
```

`DESCRIBE` is documented as round-trippable and is the toolkit's recommended way to read
current state before editing (`query-the-model.md`), so this silently produces a script that
looks authoritative and cannot run.

**Filed:** [mxcli#1006](https://github.com/mendixlabs/mxcli/issues/1006) (2026-08-31, from an
earlier v0.20.0 / Mendix 11.13.0 observation of the same emitter defect — the draft in
`pending-github-issues/` already records the dedupe). **Also observed, same probe, second
emitter defect filed separately as [mxcli#1007](https://github.com/mendixlabs/mxcli/issues/1007)
because the fix lives elsewhere:** `DESCRIBE WORKFLOW` emits canvas annotations as `annotation`
statements that mxcli's own checker rejects with `MDL-WF04` — a real 23-activity workflow
produced 13 of them from unmodified describe output. Requested fix: emit them as MDL comments,
which is MDL-WF04's own remediation advice. Same family as #619 (unquoted reserved-word
identifiers) and #978 (`DESCRIBE PAGE` rejected by mxcli's own check) — the emitter is not held
to the parser's grammar by any test. Practical consequence: `describe → exec` needs three hand
fixes before it runs — double the XPath quotes, strip the annotations, repoint the jumps
(BUG-109 / #1005). The ritual is `learned-workflow-patterns.md` §21.

---

## BUG-111: `mxcli syntax` drill-down rejects the example printed in its own help text

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: mxcli syntax workflow user-task targeting / workflow user-task / workflow parallel-split -> all exit 0 with content.

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: all three `mxcli syntax` drill-down topics exit 0. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

**Severity:** Low — costs a discovery round-trip; pushes agents to guess grammar
**mxcli version:** v0.20.0 (2026-08-28)
**Discovered:** 2026-09-03
**Reproducible:** yes, 100%

`mxcli syntax` prints, under Examples:

```
mxcli syntax workflow user-task targeting     # Drill down to targeting
```

Running it returns `Unknown topic: workflow user-task targeting`. So do
`mxcli syntax workflow user-task` and `mxcli syntax workflow parallel-split`, although
`mxcli syntax workflow` lists all of those as sub-topics. Only `mxcli syntax workflow --json`
returns the per-construct syntax and examples.

---

## BUG-115: the file-upload widget cannot be authored in MDL at all, and a page carrying one is permanently non-round-trippable

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: filemanager fm1 (Label, Type: Upload, MaxFileSize, AllowedExtensions) in dataview on FileDocument entity: check+exec ok, describe round-trips and re-checks, mx check 0 errors. Note: Pluggable FileUploader spelling not tested.

**Severity:** High — blocks the primary journey of any app that accepts a file, and forces Studio Pro into an otherwise headless pipeline
**Reproducible:** Yes, consistently
**Mendix version:** 11.12.1
**mxcli version:** v0.20.0 (2026-08-28) — re-verified on this version, not carried forward from an earlier note

### Symptom

There is no way to place a file-upload control on a page from MDL. Both available spellings fail,
for two different reasons:

**1. The built-in `Forms$FileManager` has no MDL keyword.**

```mdl
create or replace page Mod."ProbeFM" (Title: 'p') {
  filemanager fm1 (Attribute: Contents)
}
```
```
line 2:2 missing '}' at 'filemanager'
```

That is a *parse* error, not an unknown-property error — the grammar has no such widget, so there
is nothing to misconfigure. `mxcli syntax page.widgets` lists the full keyword set and contains no
file-shaped entry.

**2. The pluggable `com.mendix.widget.web.fileuploader.FileUploader` parses but fails at exec:**

```
no definition for widget com.mendix.widget.web.fileuploader.FileUploader
```

`mxcli widget init` extracts widget definitions from the project's own `widgets/*.mpk` and found 42;
FileUploader is not among them, because it is **Studio-Pro-bundled rather than shipped as an
`.mpk`** — it appears in that command's `9 skipped (built-in)` count, and its only trace anywhere
in the project tree is an Atlas locale file. So the definition mxcli needs to serialise it does not
exist on disk to be extracted.

### Consequence: the page is permanently un-round-trippable

Once a human adds the widget in Studio Pro (which is the only way to unblock the app), `DESCRIBE
PAGE` emits this in its place:

```
container ctnFileGap (Class: 'field') {
  -- Forms$FileManager (fileManager1)  -- NOT re-executable: mxcli cannot author this widget, so re-running this script would drop it
}
```

**Credit where it is due: mxcli warns loudly rather than dropping it silently**, which is the right
behaviour and much better than the alternative. But the effect is that `DESCRIBE PAGE` output for
this page is no longer round-trippable, which is the property the command is otherwise relied on
for, and any `create or replace page` regenerated from it deletes a widget a human added by hand.

On the project where this was found that forced a standing house rule — *ALTER PAGE only, never
`create or replace page`, on the page carrying the file widget* — which then has to be remembered
by every future session and every agent, forever, with silent data loss as the failure mode if it
is not. That rule is the actual cost of this bug, more than the initial block.

### Impact measured

Uploading a version was the app's central action, so this blocked the primary end-to-end journey in
the browser until a human opened Studio Pro. Everything behind the widget — the upload action, the
validation microflow including a content sniff, the version-number allocator, the parent rollup, and
the write grant on `Contents` — was built and gate-clean the whole time. A headless build reached
100% of the feature except the one control that lets a user reach it.

### Ask

Author support for `Forms$FileManager` in MDL, and more generally for the Studio-Pro-bundled
built-in widget family that `widget init` currently reports as `skipped (built-in)`. These widgets
cannot be supplied by the project (there is no `.mpk` to add), so unlike a marketplace widget there
is no user-side workaround at all — the definition has to come from mxcli or from Studio Pro.

### One loose end, NOT verified

`ALTER PAGE ... SET Caption = 'x' ON fileManager1` **passes** `mxcli check -p ... --references`,
including `Expression types OK`, against the real model. It was not executed, so whether an
`ALTER PAGE SET` against a widget mxcli cannot author actually works, silently no-ops, or corrupts
the unit is **unknown**. Worth establishing, because a check that passes on an unauthorable widget
is the `learned-detection-gaps` shape.

### Addendum (2026-09-05, a sales-coaching build, mxcli v0.19.0-nightly.c836f01 / Mendix 11.14.0): the describe → replace round trip drops an existing File Manager, and `check` reports clean

Re-found independently on a second project, with two additions to the entry above. Upstream
draft: `pending-github-issues/bug115-file-manager-widget-not-authorable.md`.

**Six spellings, one parser error.** `filemanager`, `fileuploader`, `fileupload`, `filedropzone`,
`filedocument` and `fileinput` all fail identically: `mismatched input '<spelling>' expecting '}'`.
`SHOW WIDGETS` lists `Forms$FileManager` and `DESCRIBE PAGE` reaches it — the gap is purely the
absence of a production to write one.

**The costly half is the round trip, and it passes every gate.** `DESCRIBE PAGE` of a page
containing one emits the `-- NOT re-executable` comment shown above — and **that script passes
`mxcli check --references` clean**, so describe → edit → `CREATE OR REPLACE PAGE` removes the
widget with no error at any gate. Verified on `AgentCommons.AgentImportExportFile_NewEdit`
(AgentCommons v4.2.0), which ships one. The comment itself is good behaviour and should be kept —
it names the widget and says what would be lost. The gap is that it is addressed to a human,
while `check` is what a pipeline asks, and `check` says clean.

**Workaround (restated for the pipeline case):** place the File Manager in Studio Pro, or through
the MCP write path with Studio Pro on the same machine. Build everything else (entity,
association, validation, list, form) from MDL, and never regenerate that page with `CREATE OR
REPLACE PAGE` afterwards — use `ALTER PAGE` so the widget is never in the rewritten region. Grep a
generated script for `NOT re-executable` before executing it; that string is the only signal
there is. The draft's secondary ask — a `check` warning on the marker — would turn the silent drop
into a caught one independently of whether the grammar production is ever added.

---

## BUG-118: `ALTER PAGE ... REPLACE` targeting a widget nested inside a GALLERY template's child slot drops the new widget's ContentParams/attribute binding

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: alter page replace dynamictext inside gallery template (database and microflow datasource) with container+dynamictext ContentParams [{1}=Term]: describe keeps binding; mx check 0 errors. Note: Outer-data-view variant (BUG-114 shape) not tested.

> **Upstream status 2026-10-30 (from the mxcli changelog/source; not yet retested):** FIXED in v0.22.0 with BUG-114 (mendixlabs/mxcli#1076). Retest once, then archive.

> **SAME DEFECT AS BUG-114 — do not file separately.** Merge-review verdict 2026-09-07, from the
> mxcli source (`mdl/backend/pagemutator/mutator.go`, identical at v0.20.0 and HEAD `191a0c9`):
> `applyReplaceWidgetMutator` builds the replacement widgets in
> `mutator.EnclosingEntity(target)`, and that walker (`findEnclosingEntityContext` →
> `findEntityContextInWidgets` → `widgetOwnEntity`) only ever takes an entity from a
> `DataSource` doc that carries an `EntityRef`. Two data containers never provide one: a
> **listen-to-widget (selection) data view** — `serializeDataSourceBson` writes
> `Forms$ListenTargetSource` with only `ListenTarget`, no `EntityRef` — and a **pluggable list
> (gallery, DataGrid 2) whose datasource is a microflow/nanoflow or an association without an
> `EntityRef`** (`extractPluggableDataSourceEntity` returns "" for those; the flow fallback
> `findNearestDSInWidgets` reads widget-level `DataSource` only and never looks inside
> `Object.Properties`). So the target's nearest scope is skipped and the walk keeps whatever is
> above it: an outer data view's entity → **re-scoped**, CE1613 at mxbuild (BUG-114, both
> occurrences); no outer data view at all → **empty context**, the attribute cannot resolve,
> `<unbound>`, CE0402 (this entry). Same walker, same skipped scope; the only difference is
> whether the page has an outer data view. This case is the diagnostic one — `<unbound>` is
> visible in `DESCRIBE PAGE`, the re-scope is not — so it goes into BUG-114's upstream issue as
> the second reproduction. Fix shape for both: resolve a `ListenTargetSource` through its
> target widget's entity, and a flow-sourced pluggable list through the flow's return type
> (the REPLACE path already has `resolveDataSourceFlowEntity`; the walker does not use it).

### Symptom

`alter page Module.Page { replace <widgetInsideGalleryTemplate> with { container c { dynamictext
d (Content: '{1}', ContentParams: [{1} = SomeAttr]) } } }` — replacing a single dynamictext
nested inside a GALLERY widget's template with a new wrapping container + dynamictext, with an
explicit `ContentParams` binding to an entity attribute — builds and executes with no error
(`mxcli check --references`: clean; `mxcli exec`: "Altered page Practice.Vocab_Flashcards", no
warning), but the real, flagless `mx check` gate fails:

```
[error] [CE0402] "No value specified." at Text 'flashTermG2'
```

`DESCRIBE PAGE` after the exec shows the binding was dropped outright, not merely
mis-resolved: `ContentParams: [{1} = <unbound>]`. Reproduced with both documented forms of the
attribute reference — bare (`Term`) and explicitly qualified (`$currentObject/Term`) — same
result both times.

The equivalent operation at the *top level* of a page (replacing a widget that is a direct
child of the page body, not nested inside a pluggable widget's template) does correctly carry
bindings through — confirmed working in the same project, same session, replacing a top-level
LISTVIEW with a GALLERY (see BUG-117's case 1 fix) — so this appears specific to a REPLACE
target being nested inside a pluggable widget's template/child-slot, not a general REPLACE
defect.

### What was tried, and ruled out

1. Bare attribute reference in `ContentParams: [{1} = Term]` — dropped.
2. Explicitly qualified `ContentParams: [{1} = $currentObject/Term]` — also dropped, ruling out
   an attribute-rooting/context-resolution guess as the cause.
3. Confirmed the top-level (non-nested) REPLACE case works correctly in the same project, in the
   same session, immediately prior — ruling out a general REPLACE-and-ContentParams
   incompatibility; the defect is specific to the nested-inside-a-template case.

### Root cause (inferred)

mxcli's `alter page ... replace` writer resolves a new widget's attribute/ContentParams
bindings correctly when the target is a direct child of the page's own widget tree, but does
not correctly thread that binding through when the REPLACE target is nested one level inside a
pluggable widget's template/child-slot (as GALLERY's per-item template is). The binding is
dropped entirely rather than mis-scoped, suggesting the binding-resolution code path for
nested-template REPLACE either doesn't run or resolves against the wrong (or no) data context.

### Workaround

Avoid REPLACE for any widget nested inside a pluggable widget's template if the replacement
carries a data binding (ContentParams, Attribute, etc.). Use `alter page ... { set Class = '...'
on <existingWidgetName>; }` (or other SET-based property changes) against the *already-existing,
already-bound* widget instead of replacing it with a newly-constructed one — this correctly
preserves the binding since the widget itself, not its data reference, is what's being modified.

### How to fix (suggested)

When resolving bindings for a REPLACE inside `alter page`, the binding-resolution logic should
use the same code path regardless of nesting depth or whether the target sits inside a
pluggable widget's template — most likely the fix is in how the target widget's ambient data
context (`$currentObject` and friends) is determined for a REPLACE, so it correctly recognizes a
target nested inside a GALLERY/LISTVIEW/DATAGRID template as inheriting that widget's item-level
context, the same way an INSERT into that same template already does (confirmed: the original
GALLERY template in the same script, built via a top-level REPLACE that ADDED this whole
template fresh, has correctly-bound ContentParams on its siblings — only a REPLACE targeting an
*existing* widget already inside that template loses the binding on the new widget it writes).

**Discovered:** 2026-08-25, ToeicBuddy-conversion field run (styling a flashcard's term inside a
GALLERY template), confirmed via a real `mx check` CE0402 build error (not a silent drop — the
gate caught it) plus `DESCRIBE PAGE`'s literal `<unbound>` output.

**Earlier observation of the same defect, 2026-08-21, mxcli v0.18.0, Mendix 11.13.0, an
approval-workflow conversion project (a second project — corroboration, not a duplicate):** a
`REPLACE` inside a gallery template introducing a `dynamictext` with a **two-entry**
`ContentParams: [{1} = Attr1, {2} = Attr2]`, a genuinely distinct widget name (ruling out
BUG-08's duplicate-name case) and bare attribute names (ruling out BUG-23's `$currentObject/`
case) — `check --references` clean, exec "Altered page", `DESCRIBE PAGE` shows both entries
`<unbound>`, native `mx check` CE0402 once per entry. So the defect is not limited to single-entry
arrays, and it predates v0.20.0. Second workaround, for when there is no already-bound widget to
`SET` on: `DESCRIBE PAGE` the whole page, patch only the target widget block, and re-apply it as
`create or replace page` (swap the `create or modify page` keyword describe emits), then gate on
native `mx check` — the full-page writer binds template-scoped `ContentParams` correctly; only the
`REPLACE` path does not.

---

## BUG-123: `SHOW CALLERS OF` indexes neither page button actions nor `show page` targets

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: show callers of ProbeMod.MF_Go -> ProbeMod.P1 (button action); show callers of ProbeMod.P1 -> ProbeMod.MF_ShowP (show page).

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: `show callers` lists the page whose button shows the target (`Shop.M06_Page`). On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

**Found:** 2026-09-03 (noted), confirmed and measured 2026-09-07 clearing script `87`'s drop set.

`SHOW CALLERS OF Module.Microflow` reports **no callers** for a microflow that a page button
calls. `Approval.ACT_ApprovalRun_ShowFlow` is wired to the *View flow* button on the running
overview and has been since script `68`; the index says nothing references it. The same blind
spot covers pages: nothing reports which microflows `show page Module.SomePage`, so a page cannot
be cleared for deletion from the index either.

**Why it matters more than it sounds.** `SHOW CALLERS` and `SHOW REFERENCES` are the documented
way to answer "is it safe to drop this?" — `SHOW IMPACT OF` is built on the same index. A drop
cleared that way is not cleared at all. Script `87` retired three register pages and their
microflows; clearing them honestly took a **22,836-line** `DESCRIBE` dump of every microflow and
page in the project plus a word-boundary grep, and that turned up **four microflows and three
Home tiles** the index had not mentioned. mxbuild does catch a dangling reference afterwards, so
this is a lost hour rather than a corrupted model — but the tool answers a safety question
confidently and wrongly.

**Repro:**
```
mxcli -p <project>.mpr -c "SHOW CALLERS OF Approval.ACT_ApprovalRun_ShowFlow"
→ (no callers)
mxcli -p <project>.mpr -c "DESCRIBE PAGE Approval.Approval_RunningOverview" | grep ShowFlow
→ actionbutton btnViewFlow (Action: MICROFLOW Approval.ACT_ApprovalRun_ShowFlow(...))
```

**Ask:** index widget `Action:` targets and microflow `show page` targets into the same
cross-reference table, or — if that is a larger job — have `SHOW CALLERS` state which reference
kinds it covers, so its silence is readable as "not indexed" rather than "not referenced".

---

## BUG-148: a quoted enumeration literal as the LAST member of a `create` member list draws E007 at `check`

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: quoted enum literal last in create entity attr default and microflow create member list: check 'Check passed', 0 warnings E007; mx check 0 errors.

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: a quoted enumeration literal last in a member list passes `check`. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

**mxcli:** v0.24.0 · **Mendix:** 11.13.0 · **Not filed upstream.**
**Discovered:** 2026-09-25 and 2026-09-26, a card-disbursement requirements-driven build. Three
hits: an enumeration default in a `create entity` attribute list, and two microflow
`create <Entity> ( … )` member lists.
**Reproducible:** yes. Three scratch scripts that differ only in the member's position and quoting
gave 1 warning, 0 and 0.

A fully quoted literal as the last member, such as `"Owner" = "Mod"."Enum"."Value"`, draws "Unrecognised
tokens at this position. The parser skipped to the next safe boundary so the rest of the
expression could be parsed … [E007]". The same literal earlier in the list is clean. So is the
literal unquoted in the last position (`Mod.Enum.Value`).

- In a microflow `create`, E007 is a **warning printed above "Check passed!"**, and exec writes
  the right value.
- In a `create entity` attribute list it failed the check.

**Workaround.** Write the literal unquoted, or put another member last. Also, a warning printed
under a passing check is not necessarily about your script's logic.

---

## BUG-151: `rest call … body $Var` sends the literal text `$Var`, not the variable's value

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: call rest service post ... Body: $Body -> describe 'Body: template {1} with ({1} = $Body)'; bson template Text '{1}' Expression '$Body'; mx check 0 errors. Note: Runtime payload not exercised.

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

## BUG-157: `mxcli test` / `run --test-endpoint` stopped by a signal leave AfterStartupMicroflow on `MxTest.RegisterEndpoint`; the next injection chains it to itself (StackOverflowError, the app never starts)

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: run --local --test-endpoint --db-type hsqldb: AfterStartupMicroflow became MxTest.RegisterEndpoint; pkill -TERM -> 'test endpoint removed; project restored', setting back to none, no MxTest module. Note: SIGTERM only; SIGKILL cannot be handled and was not tested.

**Severity:** High. An app goes down with no model change by the user, and the cause (a settings unit) is not where anyone looks.
**mxcli version:** v0.25.0 (field). Same code in v0.26.0 source (`cmd/mxcli/testrunner`, `12ce281`). **Mendix version:** 11.15.0 and 11.14.0 Beta
**Discovered:** 2026-10, three apps built side by side (#244): two hits in one day, one app down. A second field case on another project, 2026-10-13, reported by an external contributor (open PR #309, inbox note)
**Reproducible:** yes. Probe from the second report: start `mxcli run --local --test-endpoint` on a scratch copy, `kill -TERM` it, then `describe settings`. After-startup is still `MxTest.RegisterEndpoint` on v0.25.0.
**Not filed upstream** (draft prepared, issue #244)

**How it happens.** `mxcli test` and `run --test-endpoint` read the current after-startup
microflow, generate `MxTest.RegisterEndpoint` (plain `mxcli test`: `MxTest.TestRunner`) that calls
it after registering the endpoint, and point after-startup at the generated flow. Only a clean exit
runs the restore (`ALTER SETTINGS RUNTIME (AfterStartupMicroflow: '<original>')`). A run stopped by
a signal (an agent's background-task stop, a kill) skips it. The setting stays on the injected flow
in the on-disk model, where every other mxcli process sees it. The next injection then reads
`MxTest.RegisterEndpoint` as "the original" and generates a flow that calls itself:

```
ERROR - Core: An exception occurred while running the after-startup-action.
com.mendix.modules.microflowengine.MicroflowException: java.lang.StackOverflowError
    at MxTest.RegisterEndpoint (SubMicroflow : 'RegisterEndpoint')
    at MxTest.RegisterEndpoint (SubMicroflow : 'RegisterEndpoint')
ERROR - M2EE: Starting Mendix Runtime failed.
```

A partial clean-up makes it worse. If the `MxTest` module is removed but the setting is not, the
after-startup names a flow that does not exist: CE1613 at build, which `exec.sh`'s delta gate then
carries as a "pre-existing" error on every later script.

**Toolkit guard (#244).** `project-bin/test-scratch.sh` and `project-bin/app-restart.sh` read the
setting from the model bytes before starting. The setting is the BSON string `AfterStartupMicroflow`
in the project-settings unit (`mprcontents/4e/70/4e70063d-….mxunit`, or inside a v1 `.mpr`). This
needs no mxcli. When the value is `MxTest.RegisterEndpoint` or `MxTest.TestRunner`, both scripts
refuse and print the repair. `app-restart.sh` lets a live `--test-endpoint` app through, because it
holds the injection legitimately, and checks again after the stop. `MXTK_SKIP_MXTEST_GUARD=1` skips the check out loud, so a false refusal never blocks.

**Repair** (any one of):
- `git checkout -- mprcontents/4e/70/<settings unit>`, then `git status`: the run may also have left an `MxTest` module.
- Through `./bin/exec.sh` (an `ALTER SETTINGS`, so say so in chat; it is the statement mxcli's own cleanup runs, and it was field-proven on v0.25.0):
  `mdl 1;` `alter settings runtime (AfterStartupMicroflow: 'MyModule.ASU_Startup');` (`''` for none).
- Studio Pro: App Settings → Runtime → After startup.

**Avoid it:** stop `run --test-endpoint` with Ctrl+C in its own terminal. Never kill it or stop it
as a background task. Afterwards `git status` on the model must show the Settings unit unchanged.

---

## BUG-DRAFT-microflow-create-without-commit-silent: a `create` activity with no `commit` writes nothing and nothing says so (2026-10-15)

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: `mxcli lint` on microflow with `$o = create B2A.Prod(...)` no commit: `[CONV020] creates $o without committing it ... discarded when the microflow ends`. Note: `mxcli check` itself is still silent; the warning comes from lint (CONV020), which is what the entry asked for.

> **Upstream status 2026-10-30 (from the mxcli changelog/source; not yet retested):** FIXED in v0.28.0 (mendixlabs/mxcli#1518: lint rule CONV020). Retest, then archive.

> **NOT YET FILED.** No upstream issue found; ask is a lint rule. Verified on v0.27.0: `check` passes, no warning.

**Version:** mxcli v0.26.0 (retested on v0.27.0 where noted), Mendix 11.15, from a five-app lab project.
**What happens.** An after-startup seed did `$o = create Mod.Item (...)` twenty times without `commit $o`. `check` passed, the log said "Seeded 20", the table held 0 rows.
**Toolkit side (workaround):** write `commit $o` on the create (or `create ... commit`) and verify with a row count, never with the log line.

---

## BUG-DRAFT-partial-revoke-association-noop: `revoke R on E (write (<association>))` reports success and changes nothing (2026-09-26)

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: `revoke write (Line_Item) on entity B2A.Line from B2A.R` then `show access on entity`: `B2A.Line_Item: ReadOnly` (was ReadWrite). Note: Old-order form `revoke R on E (write (Qty, Line_Item))` also downgrades both to ReadOnly.

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: revoking write on an association leaves `Shop.Line_Order: ReadOnly`. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

> **NOT YET FILED.**

**Discovered:** 2026-09-26, on an existing-app change project, while making a component admin's guest links read-only.
**Reproducible:** yes, on a scratch copy of the model. **mxcli version:** v0.23.0. **Mendix:** 11.12.2.

**What happens.** You revoke write on association members, for example `revoke Mod.Member on Mod.Guest (write ("Group_Guests", "Guest_OrganisationEmployee"));`. It parses, `exec` reports it as applied, and mxbuild stays clean. But `SHOW ACCESS ON ENTITY` still lists both associations as `ReadWrite`. The same statement with an attribute works: `(write (Email))` turns Email into `ReadOnly`. The qualified form `(write (Mod."Group_Guests"))` gives a parse error.

**Expected:** association members are downgraded the same way attributes are. If they can't be, the statement should fail with an error. It should never be a silent no-op.

**Workaround:**
1. Revoke the role from the entity entirely: `revoke R on E;`. This removes R from every rule of E.
2. Re-grant each of R's rules from its `DESCRIBE ENTITY` line, changing only the member lists. The XPath then stays byte-for-byte the same.
3. Diff the `where` clauses before and after.
4. Verify with `SHOW ACCESS`.

Never take the exec's "applied" as proof.

**Why it matters for the toolkit.** It is a false green on a security change (`skills/learned-detection-gaps.md` class): every gate passes and the right it was meant to remove is still there.

---

## BUG-16: `datagrid` (DataGrid 2) with `ShowContentAs: customContent` columns corrupts pluggable widget BSON

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: create page with datagrid customContent columns (dynamictext, actionbutton, visible container): exec ok, `mx check` -> `The app contains: 0 errors.`. Note: Studio Pro loader not available here; mx check is the only authority used.

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: at rungs 1–4: a customContent column with a conditional Visible container builds, `mx check` 0 errors. Studio Pro's loader was not retested, so preflight STOP #1 stays. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

> **NOT RETESTED this round (v0.21.0, 2026-09-14) — pre-v0.13.0 vintage; `mxcli syntax page` no longer documents `ShowContentAs: customContent` as an explicit property (DATAGRID now routes through the unified DataGrid2 engine per the v0.21.0 changelog), and a control probe built for BUG-93 (same customContent-column family) came back inconsistent with that bug's own control — see BUG-93's note below and the retest report's "grammar-shape uncertainty" section before re-probing this one.** See [mxlabs-v0.21.0-retest-2026-09-14.md](mxlabs-v0.21.0-retest-2026-09-14.md).

**Severity:** High — `mx check` crashes on project load with NullReferenceException; page is unloadable  
**Reproducible:** Yes, consistently  
**Mendix version:** 11.10.0  
**mxcli version when found:** pre-v0.13.0 (exact unrecorded)  
**Retested on v0.13.0:** No — v0.13.0 unified the datagrid engine (#529 Phase 4); worth retesting before routing to Studio Pro  
**Discovered:** 2026-05-26, an OS 11 reference migration Script 77 (OrderRegistration_Overview_DG2)

### Steps to reproduce

```mdl
create or modify page Module."PageName" (...) {
  datagrid dgName (DataSource: database from Module.Entity) {
    column colCustom (
      Caption: 'Label',
      ShowContentAs: customContent,
      Sortable: false
    ) {
      dynamictext txtWidget (Content: '{1}', ContentParams: [{1} = Attribute])
    }
    column colAction (
      Caption: 'Action',
      ShowContentAs: customContent,
      Sortable: false
    ) {
      actionbutton btnName (Caption: 'Details', Action: show_page Module.Page)
    }
  }
}
```

### Expected behavior

DataGrid 2 page created with custom content columns. `mx check` passes.

### Actual behavior

mxcli reports success and `DESCRIBE PAGE` looks correct. But `mx check` (mxbuild) crashes on MPR load with:

```
System.NullReferenceException: Object reference not set to an instance of an object.
   at CustomWidget.GetCustomDescription(DescriptionType descriptionType)
   at UnitContentsLoader.SetPropertyValue(...)
   at UnitContentsLoader.FillProperties(...)
```

The crash fires during pluggable widget (CustomWidget) deserialization — the BSON written by mxcli for the custom content column's nested widgets does not match the DataGrid 2 widget's schema.

### Root cause (inferred)

DataGrid 2 is a pluggable widget. Its custom content column schema (`ShowContentAs: customContent`) has a specific internal BSON structure for nested widgets that differs from the standard page widget tree. mxcli serializes the nested widgets (dynamictext, actionbutton) using the standard page widget BSON format, which is incompatible with the pluggable widget's slot schema. The pluggable widget loader dereferences a null pointer when it encounters the mismatched structure.

### Does NOT affect

- `datagrid` with direct attribute columns (no `ShowContentAs`) — those serialize correctly and `mx check` passes.
- `gallery` with template columns containing any widget type — gallery is not a pluggable widget and serializes differently.

### Workaround

1. Use only **direct attribute columns** via mxcli (no `ShowContentAs: customContent`).
2. For custom content columns (status badges, action buttons, association-path fields): configure them manually in Studio Pro after mxcli creates the base datagrid with direct-attribute columns.

**Recovery if already corrupted:** restore the affected page's `.mxunit` from git:

---

## BUG-19: `ALTER PAGE` — REPLACE wrapping existing widget in CONTAINER corrupts BSON (DivContainer/WidgetObject type clash)

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: `alter page ... replace txtCost with { container ... textbox }` and `insert before txtConfirm { container ... }` inside dataview: both Altered, mx check 0 errors, describe shows containers.

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: REPLACE wrapping an existing widget in a container builds at 0 errors. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

**Severity:** Critical — project becomes unopenable in Studio Pro with InvalidCastException  
**Reproducible:** Yes, consistently  
**Mendix version:** 11.12.0 Beta  
**mxcli version when found:** v0.12.x (pre-v0.13.0)  
**Retested on v0.13.0:** No — codec engine may address type-tag handling; worth a quick retest  
**Discovered:** 2026-07-05, a Java/Angular analysis project sprint4-visual-polish.mdl

### Steps to reproduce

```mdl
-- Inside an existing dataview with a textbox:
alter page Module."PageName" {
  replace txtCost with {
    container cCostAffix (Class: 'input-affix') {
      dynamictext lblEur (Content: '€', RenderMode: Paragraph)
      textbox txtCost (Label: 'Cost *', Attribute: Cost)
    }
  }
};
```

Also triggered by inserting a container block before a widget inside a dataview body:

```mdl
alter page Module."PageName" {
  insert before txtConfirm {
    container cHeader (Style: '...') {
      dynamictext txtIcon (Content: '🗑', RenderMode: Paragraph)
    }
  }
};
```

### Expected behavior

Widget is replaced/inserted. `mx check` passes. SP loads the project.

### Actual behavior

mxcli reports success (`Altered page Module.PageName`). But SP crashes on project load with:

```
System.InvalidCastException: Unable to cast object of type
  'Mendix.Modeler.WebUI.Forms.Widgets.LayoutWidgets.DivContainers.DivContainer'
  to type
  'Mendix.Modeler.WebUI.Forms.Widgets.CustomWidgets.WidgetObject'
  at StreamingBsonUnitReader.AddListItem(...)
```

### Root cause (inferred)

The dataview's widget children list in BSON is typed to hold `WidgetObject` (custom/pluggable widget references). When mxcli writes a `CONTAINER` (`DivContainer`) into that list, it uses the wrong BSON type tag. The SP model reader enforces the typed list at load time and throws `InvalidCastException`.

Standard dataviews in Atlas use pluggable input widgets (TextBox, TextArea, etc.) — the widget list is typed for pluggable `WidgetObject`s, not layout containers. A `CONTAINER` is a `DivContainer`, not a `WidgetObject`, so it cannot be stored in that slot.

### Does NOT affect

- Inserting CONTAINER widgets at the page level (outside a dataview) — works correctly.
- Inserting CONTAINER widgets inside a LAYOUTGRID column (not a dataview widget list) — works correctly.
- Inserting ACTION BUTTONs, TEXTBOXES, DYNAMICTEXT widgets inside a dataview — those are pluggable widget types and serialize correctly.

### Workaround

**Never wrap a widget in a new CONTAINER via ALTER PAGE inside a dataview body.**

For input affixes (e.g. € prefix on Cost/Price):
- Use pure SCSS: position a `::before` pseudo-element or use a CSS `input-affix` class that overlays the prefix visually without changing the widget tree.

For decorative header blocks (e.g. danger icon before confirm text):
- Add as a `DYNAMICTEXT` sibling (not wrapped in a container), or
- Do it in Studio Pro manually after the MDL exec.

### Recovery

Restore `mprcontents/` from the last clean git commit:
```bash
git checkout HEAD -- mprcontents/ Project.mpr
```
Then restart SP.

---

## BUG-DRAFT-qual004-dg2-datasource: QUAL004 reports a `DS_` microflow as "not called from anywhere" when its only caller is a Data grid 2 datasource, and the lint ratchet fails a correct script (2026-10-14)

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: `mxcli lint` with DG2 `DataSource: microflow B2A.DS_Only` and listview `DS_ListOnly`: neither flagged QUAL004; control ZZ_Orphan and unused DS_Prod are flagged.

> **Upstream status 2026-10-30 (from the mxcli changelog/source; not yet retested):** FIXED in v0.28.0 (mendixlabs/mxcli#1513, commit `73c5ed87`: the catalog records every document a widget names). Retest, then archive and drop the lint-baseline entry.

> **Filed:** [mendixlabs/mxcli#1513](https://github.com/mendixlabs/mxcli/issues/1513) (2026-10-16, open). Upstream draft: `bug-logs/pending-github-issues/qual004-dg2-datasource-ref.md`.

**Discovered:** 2026-10-14, on an existing-app change project (a connector app). A build row created a page whose Data grid 2 is driven by a new `DS_<Entity>_<Verb>` microflow, in one script; the navigation entry came in a later script.
**Reproducible:** seen twice on one model, not yet reduced to a blank app. **mxcli version:** v0.26.0. **Mendix:** 11.15.0. macOS.

**What happens.** `check` and mxbuild were clean. `exec.sh`'s lint ratchet then reported:

```
[QUAL004] at <Module>.<Module>.DS_<Entity>_GetConfiguration
✗ lint: rule(s) rose vs baseline — QUAL004 (+1)
✗ Script applied and mxbuild is clean, but LINT ROSE — this is not a pass.
```

Both flagged flows are Data grid 2 datasources on pages in the same module and work in the running app. The datasource is the only reference they will ever have, so the finding never clears.

**What is odd.** The v0.26.0 `orphaned_elements.star` that `mxcli init` writes already counts `datasource` as an inbound kind (`MICROFLOW_ENTRY_KINDS`), and its header names a `DS_` page-datasource false positive as fixed. So the gap is most likely in what the catalog records for a **pluggable** widget's datasource (Data grid 2), not in the rule. Not probed: whether a classic data view or list view datasource clears the same finding on the same model.

**Toolkit side:** do not rename the flow or add a fake caller. Accept the rise with `bin/lint-gate.sh --update-baseline --reason "QUAL004 DS_ datasource false positive (BUG-DRAFT-qual004-dg2-datasource)"`. `skills/lint-that-actually-runs.md` → "Stock rules against the toolkit's own conventions".

**Expected:** a `DataSource: microflow X` on any widget, pluggable or not, is an inbound reference to X. `describe page` already prints it.

---

## BUG-77: BUG-75's "create/change attribute values are safe" scope claim is wrong — quoted attribute segments (`$Var/"Attr"`) DO cause CE0117 in create/change statements too, just not consistently

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: `change $Req (Name = $Req/"Name" + 'x',\n Cost = 1\n);` and create with quoted segment, closing paren on own line: describe shows `$Req/Name`, mx check 0 errors.

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: with BUG-75: a quoted attribute segment in `change` and call arguments builds at 0 errors. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

**NOT REPRODUCED (mxcli v0.21.0) — retested and archived 2026-09-14, see [archive-resolved-2026-09-14.md](archive-resolved-2026-09-14.md) and [mxlabs-v0.21.0-retest-2026-09-14.md](mxlabs-v0.21.0-retest-2026-09-14.md).**

> **REPRODUCED on v0.24.0 (2026-09-26), with one trigger isolated.** A card-disbursement
> requirements-driven build (Mendix 11.13.0) hit CE0117 at mxbuild, `check` green, twice. (1) A
> quoted member in an expression, `$Req/"ClientId"`: CE0117 "the '"<Attr>' part is incomplete",
> the quote surviving into the expression text; unquoted it built. (2) A `change $X ( … )` whose **closing paren stood on a line of
> its own**: only the **last** assignment kept its quoted names verbatim, every other assignment in
> the statement was stored clean, and moving the paren up onto the last assignment's line built at
> 0 errors. Line layout alone explains this entry's "two of three activities failed" and the clean
> v0.21.0 blank-app probe, though only the change form was isolated. The rule stands: never quote a
> segment of `$Var/Attr`, in any statement.

---

## BUG-84: `ALTER PAGE … SET DataSource = DATABASE Module.Entity` on a DataView silently wipes the datasource and reports success

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: `alter page B2A.P7 { SET (DataSource: database B2A.Prod) ON dvCust; }` -> Error: a data view cannot take a database datasource ...; describe: dvCust DataSource: $Prod unchanged. Note: Old `SET DataSource = DATABASE ...` spelling refused the same way.

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: no silent wipe: refused with `a data view cannot take a database datasource — a data view binds to a single object …`. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

> **CONFIRMED STILL OPEN on v0.21.0 — verified 2026-09-14: `SET DataSource = DATABASE Mod.Entity ON <dataview>` (braced ALTER PAGE form) still reports success and wipes the datasource; CE7007 downstream.** See [mxlabs-v0.21.0-retest-2026-09-14.md](mxlabs-v0.21.0-retest-2026-09-14.md).

> **CONFIRMED STILL OPEN on v0.20.0 — verified 2026-08-31: `SET DataSource = DATABASE Mod.Entity ON <dataview>` (braced ALTER PAGE form) still reports success and wipes the datasource; CE7007 downstream.** See [mxlabs-v0.20.0-retest-2026-08-31.md](mxlabs-v0.20.0-retest-2026-08-31.md).

**Severity:** High — silent success, corrupted widget, surfaces only at check time
**mxcli version:** v0.18.0
**Mendix version:** 11.12.0
**Discovered:** 2026-08-20, scratch page project, while retesting [[BUG-11]]
**Reproducible:** yes, deterministic

```
ALTER PAGE Mod.MyPage SET DataSource = DATABASE Mod.Customer ON dvCust;
→ "Altered page Mod.MyPage"        (no error, exit 0)
```

The DataView is left with **no DataSource at all** (`dataview dvCust {` with the property gone).
The only downstream signal is `[CE7007] Selected value is not valid for entity 'Customer'` at
check time.

A DataView cannot legitimately take a database datasource. mxcli already rejects the *association*
form at MDL time with an actionable error naming `REPLACE` as the supported route — the database
form should be rejected the same way, rather than half-applied.

**Workaround:** use `REPLACE`, or set a microflow/page-parameter datasource. Never issue the
`DATABASE` form against a DataView.

---

## BUG-100: every mxcli-scaffolded project resolves to Compose project name `docker` — unrelated projects share containers and one Postgres volume ⚠️ mechanism secondhand

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: `mxcli docker init -p ProbeApp.mpr` in dir dk100: .docker/docker-compose.yml line 14 `name: "mxcli-dk100"` (per-project).

> **Upstream status 2026-10-30 (from the mxcli changelog/source; not yet retested):** FIXED in v0.26.0 (mendixlabs/mxcli#1364: every project gets its own Compose project). Projects scaffolded earlier may still share the old `docker` volume — migrate them. Retest, then archive.

> **Mechanism trusted-but-unverified:** the root cause was reported by a peer session on the
> same machine and matches observed behaviour; it was not independently verified against
> Compose's own docs/source. The FIX below was confirmed to resolve the symptoms.

**Severity:** High — cross-project data loss: whichever project's runtime syncs its schema last can silently alter/wipe tables belonging to a different app's domain model
**Reproducible:** Yes (symptoms; see repro)
**mxcli version:** any that ships `mxcli docker init` writing `.docker/` without `COMPOSE_PROJECT_NAME`
**Discovered:** 2026-08-14, a product-provisioning PoC project, via a cross-session tip from a WMS demo project on the same machine

### Mechanism

`mxcli docker init` writes compose files into `<project-root>/.docker/`. Compose derives its
project name from the containing directory when `COMPOSE_PROJECT_NAME` is unset — and every
mxcli project names that directory `.docker`, so **every project on the machine resolves to
the same Compose project `docker`**: identical container names (`docker-mendix-1`,
`docker-db-1`), one shared named volume (`docker_postgres-data`), one default network.
Starting project B's stack tears down project A's containers as "stale" and B's schema sync
runs against A's data.

### Symptoms (none look like a naming collision at first)

App container silently "replaced" mid-session with someone else's domain model; a
previously-green e2e suite failing basic persistence assertions ("0 rows where there should
be 3"); containers gone from `docker ps` without being stopped; manually-started sidecars
(`docker run --network container:<old-id>`) silently orphaned — they keep running but proxy
into a dead network namespace. If more than one mxcli project exists on the machine, check
this FIRST before chasing an application-code theory.

### Diagnosis

```bash
docker ps -a --format '{{.Names}}: {{.Label "com.docker.compose.project.working_dir"}}'
# a docker-mendix-1 whose working_dir points at a DIFFERENT project's .docker = this bug
docker volume ls   # one docker_postgres-data doing double duty confirms it
```

### Fix

`COMPOSE_PROJECT_NAME=<short-project-slug>` in `<project>/.docker/.env`, then tear down and
redeploy. Caveats: `compose down` after the env change resolves to the NEW name and won't see
the old containers — stop/remove them explicitly; and the rename creates a **brand-new empty
volume** (`<slug>_postgres-data`) — dump first (`pg_dump`) if the current data matters.
Re-verify every manually-managed sidecar against the new container afterwards.

### Recommended upstream fix

`mxcli docker init` should set `COMPOSE_PROJECT_NAME` at scaffold time (prompt for a slug or
derive one from the `.mpr` filename) — this is a scaffolding-template gap, not a per-project
judgment call.

---

## BUG-101: mxcli-authored Gallery widget fails mxbuild CE0463 even after full regeneration ⚠️ NOT YET FILED — `add_repo` denied access to `mendixlabs/mxcli`

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: gallery page via create page: mx check 0, `mxcli docker check` passed, `mxbuild --target=deploy` BUILD SUCCEEDED, `mxcli run --local --db-type hsqldb` (mxbuild --serve) built and served, 0 CE0463. Note: Run on a temp copy, stopped with `mxcli run stop`; ports 18141/18142.

> **Upstream status 2026-10-30 (from the mxcli changelog/source; not yet retested):** CHANGED in v0.29.0 (ako/mxcli#568): `docker check` checks the project as stored by default and names the CE0463s `mxcli fix widgets` clears (also v0.28.0 #1527). Retest with the new labels.

**NOT YET FILED.** The filing session already had `mxcli-project-toolkit` (owner `mendixmau`)
attached and `add_repo` refused a cross-owner attach: `cross-tier adds are not supported in v1:
requested "mendixlabs/mxcli" but session already has repos from owner(s) [mendixmau]`. A session
started fresh with `mendixlabs/mxcli` as its initial source should be able to file this
directly. Full repro and suggested fix:
`bug-logs/pending-github-issues/gallery-widget-ce0463-survives-regeneration.md`.

**Severity:** High — a Gallery page authored entirely through mxcli passes every mxcli-side
check yet permanently fails headless `mxbuild`, and no mxcli command (`check`, `widget sync`,
full page regeneration, or single-widget regeneration with a fresh element ID) repairs it.
**Discovered:** 2026-09-01, a dashboard-publishing migration project, mxcli v0.20.0
(2026-08-28T13:22:53Z), Mendix 11.12.1, Gallery pluggable widget package 3.4.0
(`com.mendix.widget.web.gallery.Gallery`), split-model project.
**Reproducible:** Yes, consistently — retested same day, identical `elementId`/`unitId` and
message.

### What happens
Any Gallery widget mxcli authors via `CREATE PAGE` (or `ALTER PAGE ... REPLACE` with a brand-new
instance/element ID) fails headless `mxbuild` on that specific instance with:
```
CE0463: "The definition of this widget has changed. Update this widget by right-clicking it
and selecting 'Update widget', or select 'Update all widgets' to update all widgets in the app."
```
It is the only error in the build — everything else is Warning/Deprecation. Repro:
```bash
./mxcli docker check -p <project>.mpr        # 0 errors — looks fine
timeout 60 ./mxcli run --local -p <project>.mpr --ensure-db 2>&1   # mxbuild --serve; CE0463 fires
```

### Why it is not stale/corrupted instance data
1. `mxcli check <script>.mdl -p <project>.mpr --references` passes clean.
2. `mx check` (Studio Pro's own headless modeler) reports **0 errors** on the same `.mpr` — it
   appears to tolerate/auto-normalize the mismatch in-memory rather than surface it.
3. `mxcli widget sync -p <project>.mpr` reports "nothing to do", or fixes unrelated widgets
   (Image widgets elsewhere in the project) — it never detects or fixes this Gallery instance.
4. Regenerating the **entire containing page** from scratch does **not** fix it — identical
   error persists.
5. Regenerating **just the one widget instance** (fresh element ID) via `ALTER PAGE ... REPLACE`
   **still** produces the identical CE0463 error, on the new element ID.

(4) and (5) rule out stale data: a fresh element, freshly written, in a freshly regenerated
page, fails the same way. The defect is in what mxcli serializes for a Gallery widget's stored
configuration — likely a missing/mismatched property or version stamp that headless `mxbuild`'s
stricter widget-definition check enforces but `mx check` does not.

### Prevention
Treat `Gallery` (and other pluggable widgets with template/child-slot bodies) as risky
`CREATE PAGE` targets: verify with a real `mxcli run --local` / headless `mxbuild` pass, not
just `mxcli check` or `mx check` — both of those report clean on this exact defect.

### Recovery
No mxcli-side fix found. Workaround is to place/repair the Gallery widget in Studio Pro's GUI
("Update widget"), which resolves CE0463 directly, then re-export/keep working in split format.

### Toolkit-fix candidate
`learned-mdl-preflight.md` / `learned-detection-gaps.md` STOP or WARN row: "Gallery (and other
child-slot pluggable widgets) placed via CREATE/ALTER PAGE must be verified with a real
`mxcli run --local` pass before being trusted — `mxcli check` and `mx check` both pass CE0463
clean."

---

## BUG-103: `DESCRIBE MICROFLOW` emits `log` strings with embedded doubled quotes that `mxcli check` then rejects — round-trip asymmetry

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: describe microflow with log text containing double quotes and `''`, saved to file, `mxcli check` -> Check passed; re-exec of describe output created microflow. Note: describe prints `log node 'N' ...` without the level (info/warning dropped for info); not part of this entry.

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: the `describe` output re-checks clean. It prints `log node 'N' …` with no level — BUG-DRAFT-describe-log-level-omitted. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

**RESOLVED (v0.21.0) — retested and archived 2026-09-14, see [archive-resolved-2026-09-14.md](archive-resolved-2026-09-14.md) and [mxlabs-v0.21.0-retest-2026-09-14.md](mxlabs-v0.21.0-retest-2026-09-14.md).**

---

## BUG-107: an **unquoted** value in a workflow `CALL MICROFLOW … WITH (…)` segfaults the binary instead of erroring

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: workflow `call microflow B2A.ACT_Noop with (Ctx = $WorkflowContext);` -> `Syntax errors found: line 5:42 mismatched input '$WorkflowContext' expecting STRING_LITERAL`, exit 1, no panic. Note: Argument-list form `call microflow M.F(Ctx = $WorkflowContext)` is the supported spelling and builds.

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: an unquoted `WITH` value is a parse error, no panic. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

> **CONFIRMED STILL OPEN (CRASH) on v0.21.0 — verified 2026-09-14: `CALL MICROFLOW Mod.MF WITH (Ctx = $WorkflowContext);` still panics `mxcli check` with the identical SIGSEGV at `mdl/visitor/visitor_workflow.go:565`. Note: the mxcli source clone used to build v0.21.0 was sitting on an unmerged branch named `fix/workflow-with-unquoted-value-segfault` — a fix is visibly in progress upstream, but is not part of the tagged v0.21.0 release, and the crash is confirmed against the actual release binary.** See [mxlabs-v0.21.0-retest-2026-09-14.md](mxlabs-v0.21.0-retest-2026-09-14.md).

**RESOLVED (FIXED in v0.22.0, [mendixlabs/mxcli#1023](https://github.com/mendixlabs/mxcli/issues/1023)) — pending report dropped 2026-09-18.** The v0.21.0 crash above is superseded by this fix; kept for the record since it is the last confirmed-open reading before the upstream patch landed.

**Severity:** High — SIGSEGV with no diagnostic, on the natural spelling of the most common workflow activity; a one-character workaround exists but is undiscoverable
**mxcli version:** v0.20.0 (2026-08-28)
**Mendix version:** 11.14.0
**Discovered:** 2026-09-03, workflow construct probe on a blank scratch app (a PLM approval-migration project's toolkit probe)
**Reproducible:** yes, 100%, minimal repro below

The `WITH` clause's **value** must be a quoted string. Give it a bare variable — which is how
the same expression is written everywhere else in MDL — and the process dies:

```sql
CREATE WORKFLOW Probe.T PARAMETER $Context: Probe.Request
BEGIN
  CALL MICROFLOW Probe.ACT_Noop WITH (Ctx = $WorkflowContext);   -- SIGSEGV
END WORKFLOW;
```

```
panic: runtime error: invalid memory address or nil pointer dereference
[signal SIGSEGV: segmentation violation code=0x2 addr=0x58 pc=0x1059e618c]
github.com/mendixlabs/mxcli/mdl/visitor.buildWorkflowCallMicroflow(...)
	github.com/mendixlabs/mxcli/mdl/visitor/visitor_workflow.go:565 +0x5ec
```

**The discriminator is the quoting of the value, nothing else.** Probed four spellings:

| Written | Result |
|---|---|
| `WITH (Ctx = $WorkflowContext)` | **PANIC** |
| `WITH (Probe.ACT_Noop.Ctx = $WorkflowContext)` | **PANIC** |
| `WITH ("Ctx" = '$WorkflowContext')` | works |
| `WITH (Probe."ACT_Noop"."Ctx" = '$Context')` | works |

Verified end-to-end on the quoted form: `exec` writes it, native `mx check` reports **0
errors**, and `DESCRIBE WORKFLOW` reads it back as
`call microflow Probe.ACT_Noop with (Ctx = '$WorkflowContext')`.

The panic fires on plain `check`, on `check --references`, and on `exec`. It happens before
any write, so the `.mpr` is left intact (confirmed by a native `mx check` afterwards).

**What makes this worth fixing rather than documenting.** The error path that *should* catch
this is already there and already correct — omit the clause entirely and `--references` says:

```
- call microflow 'Probe.ACT_Noop': parameter 'Ctx' is not mapped — Mendix requires every
  parameter of a workflow call-microflow to be mapped (add `with (Ctx = ...)`)
```

That hint tells the author to write `with (Ctx = ...)`, i.e. an unquoted left side and an
unquoted right side, which is the spelling that crashes. The tool talks the user into the
segfault.

**Workaround:** quote the value — `WITH ("Ctx" = '$WorkflowContext')`.

---

## BUG-125: `mxcli check --references` cannot resolve ANY enumeration in an attribute declaration

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: `check t3.mdl -p ProbeApp.mpr --references` with `Col: Enumeration(B2A.Color)`: All references valid; bad enum names reported as `attribute 'Col': enumeration not found`.

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: an enumeration in an attribute declaration resolves at `check --references`. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

**NOT REPRODUCED (mxcli v0.21.0) — retested and archived 2026-09-14, see [archive-resolved-2026-09-14.md](archive-resolved-2026-09-14.md) and [mxlabs-v0.21.0-retest-2026-09-14.md](mxlabs-v0.21.0-retest-2026-09-14.md).**

---

## BUG-127: `ALTER PAGE … REPLACE` of a pluggable widget silently drops properties you wrote — a Combobox comes back with no `Attribute` and still renders

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: `alter page B2A.P8 { replace cbStageFilter with { combobox (Label, Attribute: Col, OnChange: call microflow ...) } }` (also with quoted "Col"): describe keeps Attribute: Col and OnChange; mx check 0 errors. Note: Enumeration-mode combobox tested; original was a filter control on a non-persistent attribute.

**Severity:** High — the widget draws normally and binds to nothing; only `DESCRIBE PAGE` shows it
**mxcli version:** v0.19.0-nightly.c836f01 (2026-08-27)
**Mendix version:** 11.14.0
**Discovered:** 2026-09 (a sales-coaching build, adding an OnChange to an existing filter control)
**Reproducible:** yes

`REPLACE cbStageFilter WITH { combobox cbStageFilter (Label: …, Attribute: "StageFilter",
OnChange: MICROFLOW …) }` emitted a pluggable Combobox carrying `Label` and `OnChange` and
**no `Attribute`** — with the attribute name written both quoted and unquoted. `mxcli check
--references` passed, mxbuild reported 0 errors, and the page rendered a normal-looking
dropdown that was bound to nothing and could not filter anything.

This is not "REPLACE rebuilds from what you write" behaving as documented: the property WAS
written and was dropped. It appears specific to pluggable widgets, where an unset required
property is not a model error.

**Workaround:** use a built-in widget where one will do (`RADIOBUTTONS` for a short enum), or
`DESCRIBE PAGE` after every `REPLACE` of a pluggable widget and compare property-by-property.
Do not trust the render — an unbound combobox looks identical to a bound one.

**Related:** BUG-117 (the widget-property writer silently drops property names the target
widget's schema lacks) — same silent-drop shape; whether it is the same code path is not established.

---

## BUG-146: `mxcli diff` reports false modifications on an already-applied script, and a multi-line doc comment can read as a dropped attribute

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: `mxcli diff t14b.mdl` (create or modify; String(unlimited), enum, 2-line doc comment, system attrs, grant) on already-applied script: `Summary: 0 new, 0 modified, 0 removed`, also with `--format struct`.

> **Not reproduced on v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: `diff` printed no false `- Attribute` lines on an applied script. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

**mxcli:** v0.24.0 · **Mendix:** 11.13.0 · **Not filed upstream.**
**Discovered:** 2026-09-25, a card-disbursement requirements-driven build, re-running `diff`
right after a script's first exec.
**Reproducible:** yes. The line diff, `SHOW STRUCTURE` and `DESCRIBE` after a second exec all show
the model unchanged.

`learned-mdl-preflight.md` STOP row 23 says to read the `-` lines of `diff --format struct` before
every exec. On v0.24.0, the following show up on a model the script has already produced:

- Every `String(unlimited)` attribute is shown as changed, because the script side prints plain
  `String`.
- An unchanged enumeration shows `~ Modified`, because the current side prints its name without
  the module (`create enumeration .Kind`).
- An entity whose only difference is a model-side `@Position` shows `~ Modified`.
- The four audit system members print as `Unknown` on the script side, although exec writes them
  correctly.
- Grant statements are "not compared" at all.
- **A `/** … */` entity doc comment whose second line has no leading ` * ` is parsed as an
  attribute.** A script that dropped nothing showed `- Attribute Named X, not Y`, which is a false
  STOP-23 alarm. The line diff and a post-exec `DESCRIBE` both listed every attribute.

The real changes (two added validation rules) were in the same list. So: read the line diff
(`diff` without `--format struct`) before trusting a `~ Modified`. Check every `- Attribute` name
against `DESCRIBE ENTITY` before either trusting or dismissing it. Verify grants with
`SHOW SECURITY MATRIX` after exec. Write doc comments on one line, or with ` * ` on every line.

---

## BUG-155: `alter page … set RenderMode` is refused on a dynamic text, though `create page` writes it — fix ready on a fork branch

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: `alter page B2A.P7 { SET (RenderMode: H2) ON txtTitle; }` -> Altered; describe `dynamictext txtTitle (Content: 'Hello', RenderMode: H2)`; mx check 0 errors.

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: `set RenderMode` on a dynamic text persists (`RenderMode: H2` read back). On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

**Severity:** Low — loud refusal, clean workaround; costs a full widget restatement per heading-level change
**mxcli version:** main `31eee45` / v0.21.0
**Mendix version:** 11.14.0
**Discovered:** 2026-09-22, promoting a comparison page's title to H2 on a requirements-driven RFQ project
**Reproducible:** yes — any `dynamictext`, page or snippet

`set RenderMode = H2 on txtTitle` fails with `property "RenderMode" not found (widget has no
pluggable Object)`. Root cause: the MPR backend's fixed property list in
`setRawWidgetPropertyMut` lacks `RenderMode`, so it falls through to the pluggable setter; the MCP
backend's mutator already handles it (the two lists drifted).

**Workaround:** `replace txtTitle with { dynamictext txtTitle (Content: '…', RenderMode: H2, Class: '…') }`
— restate content, params and class.

**Fix:** written, tested (fails-then-passes, revert-proven), validated on a real 11.14.0 model
(`mx check` 0 errors). Upstream package — issue draft, patch, PR body, submission steps — in
`pending-github-issues/bug155-*`. Not yet filed upstream.

**Not covered by the fix:** `set Content`/`ContentParams` on a dynamic text (parser-level),
container `RenderMode`, button `RenderType` — all still need `replace`.

---

## BUG-DRAFT-loop-var-expression-typecheck: the expression type checker is skipped inside a `LOOP` body — the identical expression is caught on a parameter and missed on a loop variable (2026-09-15)

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: mxcli check --references on enum-into-String concat in LOOP body and on parameter: both flagged E004 (SUB_LoopNormal and SUB_Param). Note: exec still refused by default check; no residual.

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: at `check`: the loop-body assignment is flagged (E009, exit 1). `exec` still writes it and `mx check` gives CE0117 — BUG-DRAFT-exec-writes-what-check-refuses. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

> **Upstream status 2026-10-30 (from the mxcli changelog/source; not yet retested):** FIXED in v0.23.0 (mendixlabs/mxcli#1100: type checking covers every locally declared variable). Retest, then archive.

> **FILED UPSTREAM 2026-09-15 — https://github.com/mendixlabs/mxcli/issues/1100**

**Discovered:** 2026-09-15, building diagnostic microflows during the v0.22.0 workflow retest
(retest log held in PR #52).
**Reproducible:** yes, minimal A/B with control, on a disposable `mxcli new` scaffold.
**mxcli version:** `v0.22.0-15-g7b42100d` (`main` HEAD, 2026-09-15). **Mendix:** 11.13.0.

**mxcli already has the rule and states it well** — concatenating an `Enumeration` into a `String`
is refused at `check` time with `E004` and a named fix:

```
✗ The '+' operator concatenates Strings. The other operand is Enumeration, which cannot be
  concatenated with a String directly.  [E004]
    → Wrap the non-String operand in toString().
```

**The same expression one line deeper, inside a `LOOP`, is not checked at all.** Measured on a
blank 11.13.0 app with `Probe.Request(Status: Enumeration(Probe.ENUM_Status))`:

| Shape | `mxcli check` | native `mx check` |
|---|---|---|
| `$Req/Status` on a **parameter**: `$out = 'status=' + $Req/Status;` | **refused, E004** | — (never written) |
| `$r/Status` on a **loop variable** over the same entity | **Check passed!** | **CE0117** "Error(s) in expression." |

```
-- passes mxcli check, execs, and fails the native build
CREATE OR MODIFY MICROFLOW Probe.SUB_LoopNormal () RETURNS String
BEGIN
  DECLARE $out String = '';
  RETRIEVE $reqs FROM Probe.Request;
  LOOP $r IN $reqs BEGIN
    $out = $out + $r/Status;      -- Enumeration into a String
  END LOOP;
  RETURN $out;
END;
```

`mxcli check` → `Check passed!`; `exec` → `Created microflow: Probe.SUB_LoopNormal`; native
`mx check` → `[error] [CE0117] "Error(s) in expression." at Change variable activity 'Change
variable out'`. Dropping the microflow returns the project to 0 errors.

**Why it matters beyond this one rule.** The gap is not "enum concatenation" — that rule works.
It is that **loop-variable member access appears to be untyped for the whole expression checker**,
so every rule the checker enforces is silently off inside the construct where list processing
actually happens. This is the `a green mxcli check is not evidence` class again, and it is worse
than a missing rule because the rule visibly exists and fires correctly three lines earlier.

**Fix:** type the loop variable from the list it iterates (the list's entity is already resolved —
`RETRIEVE $reqs FROM Probe.Request` is in the same flow) and run the existing expression checks
over `LOOP` bodies. Worth auditing whether other block-scoped variables (`FILTER`'s
`$currentObject`, `on error` handlers) have the same hole.

---

## BUG-DRAFT-microflow-header-grammar: a microflow header without `()` fails `check` with three parse errors that point at `returns` and `List of`, not at the missing parentheses (2026-10-14)

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: check on 'create microflow M.Name returns List of ...' -> one error 'a microflow header needs its parameter list in parentheses, even when it is empty'. Note: single precise parse error at the mistake.

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: one precise parse error, "a microflow header needs its parameter list in parentheses, even when it is empty — they are not optional: write `create microflow … () returns …`". On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

> **Upstream status 2026-10-30 (from the mxcli changelog/source; not yet retested):** FIXED in v0.28.0 (mendixlabs/mxcli#1514: a header without parentheses is one error at the mistake). Do not file. Retest, then archive.

> **NOT YET FILED.** The grammar is as designed; the ask upstream is a clearer message.

**Discovered:** 2026-10-14, on an existing-app change project (a connector app), while drafting a small list-transforming microflow: no parameters, returns a list, lives in a sub-folder, loops over the list and sets one attribute.
**Reproducible:** yes, on every such header. **mxcli version:** v0.26.0. **Mendix:** 11.15.0. macOS.

**What happens.** The natural-language header shape

```
create microflow M.Name returns List of M.E in '<Folder>' …
```

fails `mxcli check` with

```
line 11:2  missing '(' at 'returns'
line 11:10 missing ':' at 'List of'
line 12:2  mismatched input 'in' expecting ')'
```

The parser takes `returns` as the start of a parameter, so the second and third messages describe a parameter list that was never written. The agent spent a check cycle guessing.

**Fix (built clean: check, exec, mxbuild, lint ratchet):**

```
create microflow M.Name ()
  returns List of M.E
  folder '<Folder>'
begin
  …
  loop $M in $L begin
    change $M (A = <expr>);
  end loop;
  …
end;
```

1. The parameter parentheses are mandatory even when empty.
2. Placement is the `folder '…'` clause, not `in`.
3. A list member is changed inside `loop … begin … end loop;` with `change $var (…)`; there is no `foreach`/`for`.

**Expected:** when `returns` follows the microflow name directly, `check` says "parameter list `()` required before `returns`" instead of three cascading errors.

**Toolkit side:** `learned-microflow-patterns.md` → "Additional MDL Syntax Rules", first bullet.

---

## BUG-DRAFT-rename-page-renames-folder: `rename page` renames a same-named folder instead of the page, and reports success (2026-09-25)

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: same-named older folder Pages/Same + page Same; mxcli rename page ProbeMod.Same Same_Overview -> page renamed, folder Pages/Same untouched in show pages. Note: exact entry shape (folder older than page).

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: `Renamed page: Shop.Twin → Shop.TwinRenamed`. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

> **Upstream status 2026-10-30 (from the mxcli changelog/source; not yet retested):** FIXED in v0.29.0 source (commit `63ad914b`, ako/mxcli#1443, mendixlabs/mxcli#1545; also microflows, nanoflows, constants, enumerations, Java actions, workflows). Retest, then archive and drop the pending draft.

> **NOT YET FILED** — paste-ready draft in `bug-logs/pending-github-issues/rename-page-renames-folder.md`.

> **Status:** reported on v0.23.0 by a colleague; **v0.24.0: verified** 2026-09-25 on a scratch copy of a small PoC model, but only when the folder unit is older than the page. Three shapes did **not** reproduce: page at the module root with folder `Pages/Dup`, page in `Pages` beside `Pages/Dup`, and page name equal to the module name. In each, the folder was created by a `move` *after* the page. The shape that reproduces: `move page RenA.Other to folder 'Pages/Same'` first, then `create page RenA.Same`, then `mxcli rename -p app.mpr page RenA.Same Same_Overview`. That printed `Renamed page: RenA.Same → RenA.Same_Overview`. `show pages in RenA` then listed `RenA.Same` unchanged and `RenA.Other` in folder `Pages/Same_Overview`. `git status` showed one changed unit, whose `$Type` is `Projects$Folder`. **Root cause (v0.24.0 source):** `RenameDocumentByName` in `mdl/backend/modelsdk/infrastructure_write.go` walks every unit in the module's container set and rewrites the first one whose top-level `Name` equals the old name. It never checks `$Type`, and folders are units, so unit order decides the outcome. Upstream: the same code is on `main` (2026-09-24); no fix found.

**Discovered:** 2026-09-22..24, same field report as above.
**mxcli version:** v0.23.0 (field), v0.24.0 (retest). **Severity:** High. The wrong object changes silently.

**Repro:** see the status line. In the field the shape was page `ModuleA.PageX` alongside a folder
`Pages/PageX` in the same module.

**Expected:** the page is renamed. A folder never matches a `rename page`.

**Actual:** the folder is renamed. The page keeps its name, but callers are rewritten to the new
page name (3 in the field), so mxbuild reports CE1613 "page … no longer exists" on each caller.

**Impact:** silent wrong change. The success line and the caller count look right.

**Workaround:** after every `rename page`, read the model back (`show pages in ModuleA`). If a
folder of the same name exists, move its documents to a temporary folder, drop the folder, rename
the page, then move the documents back.

---

## BUG-DRAFT-run-local-scheduled-events-off: `run --local` boots with scheduled events off and says so only in the runtime log (2026-10-15)

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: mxcli run --local --db-type hsqldb; runtime.log: 'Core: Synchronizing scheduled events: All'. Note: default now ALL; --runtime-setting ScheduledEventExecution=NONE documented to turn off; run --help states it.

> **Upstream status 2026-10-30 (from the mxcli changelog/source; not yet retested):** FIXED in v0.28.0 (mendixlabs/mxcli#1528: `run --local` boots with scheduled events running and says so). Retest, then archive.

> **NOT YET FILED.** Upstream issue drafted. `--runtime-setting` exists in v0.27.0; nothing prints or defaults the setting.

**Discovered:** 2026-10-14/15, a five-app lab project. **mxcli version:** v0.26.0 (checked against the v0.27.0 source). **Mendix:** 11.15.0. macOS.

**What happens.** A lapse or retry scheduled event never runs; the log says "Synchronizing scheduled events: None". `--runtime-setting ScheduledEventExecution=ALL` fixes it. Passing it through a restart wrapper that rewrites the shared start command overwrote that command.

**Workaround:** start once with `--runtime-setting ScheduledEventExecution=ALL` and keep it in the project's own start line. Already taught for tests in `skills/testing-shape.md` ("`run --local` starts with scheduled events off").

**Toolkit side:** the skill paragraph exists; this entry makes it findable by symptom.

---

## BUG-DRAFT-stale-init-claude-md-declare-object: a project `CLAUDE.md` written by an older `mxcli init` still teaches `DECLARE $Var Module.Entity;`, which v0.22 `check` rejects (MDL043/CE0053) — and the generated file carries no version stamp, so nothing flags it after an upgrade (2026-09-17)

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: mxcli init --sync-skills app: stale DECLARE line inside mxcli markers replaced ('Refreshed the mxcli section of CLAUDE.md'); unmarked old file: 'has no mxcli section markers, so it was not refreshed. Run mxcli init once'. Note: stale file is refreshed or flagged; an unmarked file is not auto-fixed but the user is told. Note sync takes a project dir arg, not -p.

> **Upstream status 2026-10-30 (from the mxcli changelog/source; not yet retested):** FIXED in v0.25.0 (ako/mxcli#952: `mxcli init --sync-skills` refreshes the mxcli section of CLAUDE.md, and an older binary says so). Point the workaround at `init --sync-skills`; retest, then archive.

**Discovered:** 2026-09-17, during the skill-freshness A/B/C run (`process/skill-freshness-2026-09-17.md`) on a scratch copy of a requirements-driven graph PoC. Nine of 33 fresh drafting runs, across every arm, wrote the form and failed `check` on it.
**Reproducible:** yes — any project whose `CLAUDE.md` was generated by an init at or before v0.16.0 and whose binary is now v0.22.0. Check-only; no build or Mendix version exercised (the rule is validator-side).
**mxcli version:** `v0.22.0 (2026-09-14)` for `check` and the init probe; the stale scaffold came from a v0.16.0-era init.

### What happens

The PoC's `CLAUDE.md` "Microflows — Supported Statements" table (a block `mxcli init` wrote, not the toolkit) lists:

```
| Variable declaration | `DECLARE $Var Type = value;` |
| Entity declaration   | `DECLARE $Entity Module.Entity;` |
```

An agent that reads that table as authoritative writes the second form. Golden probe (`declare-object.mdl`, verbatim v0.22 output):

```
CREATE MICROFLOW Freshness.Probe_DeclareObject (
  $Customer: Freshness.Customer
)
RETURNS Boolean AS $IsValid
BEGIN
  DECLARE $IsValid Boolean = true;
  DECLARE $Other Freshness.Customer;
  RETURN $IsValid;
END;
/
```

```
✓ Syntax OK (1 statements)
  ✗ declare '$Other' creates an object variable of type Freshness.Customer, but Mendix does not
    allow the Create Variable activity to hold an object (CE0053). Get the object from a microflow
    parameter, a retrieve, or a create object instead — do not declare an object variable.
    (If Freshness.Customer is an enumeration, write it as Enumeration(Freshness.Customer).) [MDL043]
      at Freshness.Probe_DeclareObject
1 issues: 1 errors, 0 warnings, 0 info
```

The validator is right and its message is good. The parameter form with the sigil (`$Customer: Freshness.Customer`) in the same probe is **accepted** — an earlier draft of the freshness report claimed v0.22 rejects it too; it does not. Only the `DECLARE` row is wrong.

### Why it is a generator defect and not a template defect

Probe: `mxcli init --tool claude` (v0.22.0) into an empty directory. The generated `CLAUDE.md` no longer contains the statement table at all, and the bundled `cheatsheet-variables/SKILL.md` line 26 states the restriction correctly ("Never `declare` an object … flagged as MDL043"). So the *current* template is right. The defect is the upgrade path:

1. **`init` overwrites, so nobody re-runs it** (see `skills/bootstrap-project.md` ordering rule — it clobbers `CLAUDE.md` and `.claude/settings.json` without merging). Every project scaffolded before the row was removed keeps teaching the rejected form for the life of the project.
2. **The generated file has no version stamp.** Neither a human nor a script can tell which init wrote a `CLAUDE.md`, so nothing — not `mxcli` itself, not a sync script — can say "this scaffold predates a template fix".
3. **The removal was silent.** No release note lists template rows that were retired, so a consuming project cannot grep for what it should delete.

**Impact.** In the freshness run the only thing that stopped drafters using the form was the toolkit's `learned-microflow-patterns.md` (arm C without its Dto section: 2 of 3 drafts regressed to a declared object variable). A project running the bundled skills alone inherits the wrong row as the highest-authority document in the tree.

### Upstream ask (paste-ready)

> **`mxcli init` writes no version stamp into the generated `CLAUDE.md`/`AGENTS.md`, and `init` overwrites rather than refreshes — so a project scaffolded by an older release keeps template rows the current validator rejects.**
>
> Repro: a `CLAUDE.md` from a v0.16.0-era `init` lists `DECLARE $Entity Module.Entity;` under "Supported Statements". v0.22.0 `check` rejects that form with MDL043 (CE0053), correctly. v0.22.0 `init --tool claude` no longer emits the row. There is no way to discover the drift from inside the project: the file carries no `generated by mxcli vX.Y.Z` marker, `init` is documented as destructive so it is not re-run, and the release notes do not list retired template rows.
>
> Asks, in order of value: (1) stamp the generating version into every generated file (`<!-- mxcli init v0.22.0 -->` is enough); (2) `mxcli init --check` (or a one-line warning from any command) when the binary's template is newer than the stamp; (3) a `--refresh` that rewrites only the generated blocks and leaves user text alone, or failing that a "template rows retired" section in release notes.

### Toolkit side (built 2026-09-21)

- `bin/sync-project.sh` now warns, report-only, when the `DECLARE $<var> <Module>.<Entity>;` row is present in a project's `CLAUDE.md` (stale `mxcli init` row — re-run init or strip it), alongside its existing stale-ledger-row warning.
- `skills/bootstrap-project.md`: the audit pass strips the row when merging into an init-generated `CLAUDE.md`.
- Still open: until a stamp exists upstream, record `mxcli --version` in `PROJECT.md` at init time so the drift is at least dated.

---

## BUG-07: `ALTER PAGE SET content` fails on DYNAMICTEXT widgets with ContentParams

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: alter page set (content:'Greetings {1}!') on dt1 -> describe shows new Content, ContentParams kept; docker check 0 errors. Note: tested on dynamictext in dataview with ContentParams.

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: `alter page … set content` on a dynamic text with ContentParams sets the content (the old `ContentParams ({1} = Name)` stays, harmless). On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

**Severity:** Low — silent failure (SET returns success but value doesn't change)  
**Reproducible:** Yes  
**Mendix version:** 11.10.0  
**mxcli version when found:** pre-v0.13.0 (exact unrecorded)  
**Retested on v0.13.0:** No

### Steps to reproduce
1. Create a page with a `dynamictext` widget that has `ContentParams` (e.g. `Content: '{1}', ContentParams: [{1} = SomeAttr]`)
2. Run `ALTER PAGE Module.Page { SET content = 'New Text' ON widgetName }`

### Expected behavior
Content is updated to `'New Text'` and ContentParams are cleared.

### Actual behavior
Error: `property "content" not found (widget has no pluggable Object)`
The widget retains its original `Content: '{1}'` value.

### Root cause (inferred)
Dynamictext widgets with ContentParams use a pluggable widget storage format internally.
The `SET content` operation targets the simple text property, which does not exist on
the pluggable variant. These are two distinct internal types.

### Workaround
Use `REPLACE widgetName WITH { dynamictext newName (Content: 'New Text') }` — but use a
**different name** for the replacement widget (see BUG-08). The REPLACE drops the old widget
(including its ContentParams) and inserts a clean new one.

**Discovered:** 2026-05-21, an OS 11 reference migration script 34 (fixing CE0720 on lblHdrAction).

---

## BUG-10: Filter `Attributes` list — syntax checker and executor are inconsistent

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: replace tf0 with textfilter tf1 (attributes:[Name]) -> check OK, exec Altered page, describe shows Attributes: [Name], docker check 0 errors. Note: qualified [Mod.Ent.Attr] form is now refused at reference check (short form is the accepted spelling).

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: `textfilter tf1 (attributes: [Name])` persists; `mx check` 0 errors. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

**Severity:** Medium — requires workaround to configure multi-attribute or correctly-bound filters via mxcli  
**Reproducible:** Yes, consistently  
**Mendix version:** 11.10.0  
**mxcli version when found:** pre-v0.13.0 (exact unrecorded)  
**Retested on v0.13.0:** No — v0.13.0 unified datagrid widget engine may have addressed the check/exec grammar split; not verified

### Symptom

`textfilter` and `datefilter` `Attributes` lists behave differently depending on how mxcli is invoked:

| Invocation | Short name `[CustomerCode]` | Qualified `[Module.Entity.Attribute]` |
|------------|---------------------------|--------------------------------------|
| `mxcli check` (syntax check) | ✅ Accepted | ❌ Rejected — "extraneous input '.'" |
| `mxcli exec` (executor) | ⚠️ Silently skipped — "invalid attribute path: expected Module.Entity.Attribute format" | ✅ Applied correctly |
| `mxcli -c` inline (executor) | ⚠️ Silently skipped | ✅ Applied correctly |

Result: no combination of check + exec succeeds with a valid attribute binding. Short names pass the check but are silently dropped at exec. Qualified names fail the check but work at exec.

### Workaround

Skip `mxcli check` for filter blocks and use `mxcli -c` inline with the qualified `Module.Entity.Attribute` format:

```bash
./mxcli -p Project.mpr -c "alter page \"Module\".\"PageName\" {
  replace oldFilter with {
    textfilter newFilter (Attributes: [Module.Entity.Attribute1, Module.Entity.Attribute2])
  }
}"
```

Note: due to BUG-08 (REPLACE with same name fails), the replacement filter must use a **different name** than the widget being replaced.

### Root cause (inferred)

The mxcli parser grammar does not allow dots inside `[]` attribute lists (treats them as separate tokens). The executor uses a separate path-resolver that requires the qualified format to look up the attribute GUID. These two code paths are not aligned.

**Discovered:** 2026-05-22, an OS 11 reference migration script 35 (OrderRegistration_Overview gallery filter extension).

---

## BUG-68: Snippet datagrid columns/sort bars cannot reference system (`autocreateddate`) or generalized (inherited) attributes — resolves fine in a PAGE datagrid, fails under native mxbuild in a SNIPPET datagrid

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: snippet datagrid with AutoCreatedDate column + inherited attrs (child extends base): exec ok; docker check 0 errors. Note: sort bars not separately tested.

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: a snippet DG2 column on a system attribute builds at 0 errors. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

**NOT REPRODUCED (mxcli v0.21.0) — retested and archived 2026-09-14, see [archive-resolved-2026-09-14.md](archive-resolved-2026-09-14.md) and [mxlabs-v0.21.0-retest-2026-09-14.md](mxlabs-v0.21.0-retest-2026-09-14.md).**

---

## BUG-86: MDL044's new write barrier is microflow-only — the identical expression in a `create nanoflow` passes `check`, is written, and fails the build with `CE0117`

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: check on create nanoflow with currentDeviceType()/currentDateTime(): MDL044 error for NF_Dev and NF_Dt; exec refuses 'Nothing was written'. Note: microflow case flagged too.

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: MDL044 refuses `currentDateTime()` in a nanoflow too. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

> **STILL OPEN on v0.21.0 — verified 2026-09-14: `currentDeviceType()` in a CREATE NANOFLOW still passes `check`/`exec` (no MDL044 warning fires outside microflows) and native mxbuild still fails `[CE0117]` at the Create-variable activity.** See [mxlabs-v0.21.0-retest-2026-09-14.md](mxlabs-v0.21.0-retest-2026-09-14.md).

> **PARTIALLY RESOLVED / STILL OPEN on v0.20.0 — verified 2026-08-31: `currentDeviceType()` in a CREATE NANOFLOW still passes check+exec and fails the build CE0117 (isolated by drop-and-recheck). The `[%CurrentDeviceType%]` token form now builds CLEAN in a nanoflow on 11.13, so the remediation note stands corrected.** See [mxlabs-v0.20.0-retest-2026-08-31.md](mxlabs-v0.20.0-retest-2026-08-31.md).

**Severity:** High — `check` does not even lint the nanoflow case, so this is worse than the
microflow situation was before the barrier landed
**mxcli version:** v0.18.0
**Mendix version:** 11.12.0
**Discovered:** 2026-08-20, while retesting [[BUG-30]]
**Reproducible:** yes, deterministic

`validateMicroflowRules` (`mdl/executor/validate.go:1081`) takes `*ast.CreateMicroflowStmt` and is
called from exactly one site, `cmd_microflows_create.go:50`. `execCreateNanoflow`
(`cmd_nanoflows_create.go:18`) never calls it. So for `create nanoflow`:

1. `currentDeviceType()` → `check` **passes**, `exec` **writes**, build fails `CE0117` — the
   original BUG-30 symptom, one statement kind over.
2. `[%CurrentDeviceType%]` → same, `CE0117`. This matters because BUG-30's own remediation says
   "only the bracket-percent token form works" — true for **page conditional visibility**, false
   inside a **nanoflow expression**. Anyone applying the logged workaround in a flow context swaps
   one `CE0117` for another.

**Fix wanted:** call the same rule set from `execCreateNanoflow` (and from `check`'s nanoflow path).

**Workaround:** compute the device type outside the nanoflow, or gate on a page conditional
visibility expression where the token form is genuinely valid.

---

## BUG-92: `ALTER PAGE INSERT` silently no-ops against a wrong-but-plausible anchor, and drops the whole INSERT on an empty caption — both can leave invisible orphaned duplicate widgets

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: insert after dg1.NoSuchCol -> check refuses 'column not found... available columns'; empty caption '' customContent insert applied; second identical insert refused 'duplicate widget name'; docker check 0 errors. Note: traps 1-3 exercised; no orphan duplicates (CE0495) seen.

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)** (trap 1): a wrong anchor is refused, `widget "btnDoesNotExist" not found`, nothing written. Trap 2 was not retested. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

> **NOT RETESTED this round (v0.21.0, 2026-09-14) — the multi-trap repro (customContent-column anchor, empty-caption drop, then a 5-retry sequence to expose orphaned duplicates via native mxbuild CE0495) needs more fixture-building time than this round had.** See [mxlabs-v0.21.0-retest-2026-09-14.md](mxlabs-v0.21.0-retest-2026-09-14.md).

> **v0.24.0 (2026-09-27): a wrong column name now fails loudly and names the rule (Trap 1's
> addressing half).** On a card-disbursement requirements-driven build (Mendix 11.13.0),
> `alter page … on colCase` against a Data grid 2 column was refused with: *"widget "colCase" not
> found. DataGrid2 columns are addressed by a derived name (the bound attribute, or the caption),
> not the name written in MDL — available columns: Case, Client, Package___channel, State,
> Deadline, Updated (run DESCRIBE PAGE to confirm)"*. Spaces and slashes in a caption become `_`
> runs (`Package / channel` → `Package___channel`). Address the column by a name from that list.
> Traps 2 and 3 were not retested.

**Severity:** High — the actually-costly failure mode is not the no-op itself but that repeated
retries against it leave orphaned duplicate widgets invisible to `DESCRIBE PAGE`, which native
`mx check` then rejects
**Reproducible:** Yes, consistently (isolated via disposable scratch-file A/B testing)
**Mendix version:** 11.13.0

**Distinct from BUG-18/BUG-18's `ConditionalXSettings` blank-AttributeIdentifier corruption** —
this is an `ALTER PAGE INSERT` targeting/validation gap plus a storage-tree accumulation issue,
not a blank-AttributeIdentifier writer.

### Trap 1 — wrong-but-plausible target silently no-ops

`insert after dgCases.ApplicationCount` (a column whose derived name matched `describe page`'s own
printed output exactly) completed with `mxcli exec`'s normal "Altered page ..." success message
and **no error**, but added nothing — confirmed via `DESCRIBE PAGE` showing no new widget,
reproduced twice across two separate full-script executions. The *identical* `insert after`/
`insert before` statement targeting a different, working column (`dgCases.colOpen`) succeeded
immediately. Root cause not fully isolated — the working hypothesis is that `ApplicationCount` is
a plain attribute-bound column (`Attribute: ApplicationCount`, no nested widgets) while `colOpen`
is a `customContent` column with a nested `actionbutton`, and `INSERT AFTER/BEFORE` may require
the anchor to itself be a customContent-style column — untested against a plain attribute-bound
anchor elsewhere to confirm this generalizes.

### Trap 2 — an empty `caption: ''` on the new column silently drops the entire INSERT

Even after retargeting to the working anchor (`colOpen`), a column declared with `caption: ''`
(matching the column header's actual intended blank appearance) still silently inserted nothing —
no error, no widget. Giving the same column a real non-empty caption (matching `colOpen`'s own
precedent, which is non-empty for the same customContent-column reason, even though its rendered
header is expected to read as blank/icon-only) made the insert succeed immediately.

### Trap 3 — the actually-costly one: repeated debugging attempts do NOT cleanly no-op; they leave orphaned duplicate widgets invisible to `DESCRIBE PAGE`

After finally getting a real, visible INSERT to work (confirmed via a single `DESCRIBE PAGE` call
showing exactly one clean `column`/`actionbutton` pair), native `mx check` (NOT
`mxcli check --references`, NOT `mxcli exec`, NOT a single `DESCRIBE PAGE` call — all four were
silent) reported:

```
[error] [CE0495] "Duplicate name 'btnStartSigning'." at Action button 'btnStartSigning',
Action button 'btnStartSigning', Action button 'btnStartSigning', Action button 'btnStartSigning',
Action button 'btnStartSigning'
```

Five instances, matching the five `mxcli exec` attempts made against the same target widget name
across the Trap 1 → Trap 2 → working-version debugging sequence (two silent-per-`DESCRIBE`
"no-ops" against the wrong anchor, one silent-per-`DESCRIBE` "no-op" with the empty caption, and
two of the final working-caption version). **The lesson: what a single `DESCRIBE PAGE` call
reports as "nothing happened, safe to retry with a fix" is not reliable evidence that nothing was
written** — some or all of those apparent no-ops actually wrote a widget into a part of the page's
storage tree that `DESCRIBE PAGE`'s serializer does not walk/render, but that native mxbuild's
uniqueness check still sees and collides on.

### Workaround

If an `ALTER PAGE INSERT` against the same widget name has been retried more than once while
debugging Trap 1/Trap 2-style failures, do **not** trust a clean `DESCRIBE PAGE` as proof the page
is now duplicate-free. Rebuild the whole page via `create or replace page` with the full widget
tree written out literally (copied from the last known-good `DESCRIBE PAGE` output, plus the one
new widget). `create or replace` regenerates the entire tree from the literal definition, so it
cannot contain orphans — unlike `ALTER PAGE`, there is no accumulation risk. Confirmed via native
`mx check`: 0 errors after the rebuild, versus 5x CE0495 before it.

### Bonus false-positive noted along the way

`mxcli check --references` flagged the rebuilt page's pre-existing `col1`/`col2` layoutgrid column
names (reused identically across three separate `row`s, completely unchanged from the page's
already-live, already-passing-native-check state) as `"duplicate widget name 'col1' (used 3
times)"` / `'col2' (used 2 times)"`. This is a **false positive of the checker's own
`--references` validation** — native `mx check` has never flagged this pre-existing pattern,
meaning `column` names are actually scoped to their parent `row`, not page-wide, contrary to what
the checker's stricter duplicate-name rule assumes. Don't treat every `--references` "duplicate
widget name" report as ground truth for whether a page will actually fail native `mx check` —
cross-check against native `mx check` before treating it as blocking.

**Discovered:** 2026-08-14/15, PROJECT-I (a mock-API integration POC project, `PackageCase_Overview` datagrid).

---

## BUG-93: `ALTER PAGE REPLACE` of a `DATAGRID` column with `ShowContentAs: customContent` silently drops any nested `dropdownfilter` widget

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: replace dgI.St with customContent column containing dynamictext + dropdownfilter ddSt2 -> describe shows dropdownfilter ddSt2 kept; docker check 0 errors. Note: column addressed by bound attribute name.

> **NOT RETESTED this round (v0.21.0, 2026-09-14) — grammar-shape uncertainty: `mxcli syntax page` no longer documents `ShowContentAs: customContent` explicitly (DATAGRID now routes through the unified DataGrid2 engine per the v0.21.0 changelog), and a control probe built for this round (a `FILTER` block on a plain, non-customContent column — which this bug's own text says round-trips fine) instead silently dropped the whole `FILTER` on `CREATE PAGE`, inconsistent with the original control. Likely not exercising the same code path; needs deeper investigation of the current filter/column mechanism before a real verdict.** See [mxlabs-v0.21.0-retest-2026-09-14.md](mxlabs-v0.21.0-retest-2026-09-14.md).

**Severity:** High — passes every automated gate (`mxcli check --references`, `mxcli exec`, `mxcli docker check`) with no error, but the filter widget never lands in the model; the only way to catch it is a targeted `DESCRIBE PAGE` diff against sibling columns
**Reproducible:** Yes, consistently (isolated via disposable scratch-file A/B testing: a plain non-customContent column with only a `dropdownfilter` round-trips fine; the identical `dropdownfilter` becomes silently unreadable the moment its column also carries `ShowContentAs: customContent`, regardless of what else is in the column)
**Mendix version:** 11.13.0

### Symptom

`ALTER PAGE ... REPLACE <column>` on an existing customContent `DATAGRID` column (e.g. a
`RunStatus` pill column rendered via a nested `container`/`dynamictext`), adding a `dropdownfilter`
alongside the existing customContent widgets, completes cleanly:

- `mxcli check --references` — 0 errors
- `mxcli exec` — reports success, no error
- `mxcli docker check` (mxbuild gate) — 0 errors

But a follow-up `DESCRIBE PAGE` on the executed result shows the customContent pill container
intact, with **no `dropdownfilter` anywhere on the page**. This is a genuine silent drop, not a
`DESCRIBE`-emitter rendering gap — confirmed by cross-checking that pre-existing filters on
sibling, non-customContent columns (`fKind`, `fSequence`, `fCoarse` in the reproducing case) DO
render correctly in the same `DESCRIBE PAGE` output.

### Root cause (as isolated)

Not fully diagnosed at the BSON level, but narrowed via two throwaway scratch-file tests: a plain
column (no `ShowContentAs: customContent`) containing only a `dropdownfilter` writes and reads
back correctly every time. The same `dropdownfilter`, added to a column that also declares
`ShowContentAs: customContent`, is silently discarded on write — regardless of what other widgets
share the customContent column. This looks like an mxcli MDL-writer gap specific to the
customContent `DATAGRID` column type, distinct from the already-logged `dg2-grid-pattern.md`
"filtersPlaceholder"/pluggable-DG2 filter gaps — this is an MDL-native `DATAGRID` (v1-style)
customContent column, not a pluggable DG2 form.

### Workaround

Do not add a `dropdownfilter` inside an existing customContent column. Leave the customContent
column completely untouched (zero risk of the drop) and `INSERT AFTER` (or `BEFORE`) it a new
sibling column bound to the same attribute, whose only content is the `dropdownfilter`. Confirmed
via native `mx check`: 0 errors, and a follow-up `DESCRIBE PAGE` shows the new column's filter
intact alongside the original, unmodified customContent column. Tradeoff: the attribute's plain
enum-caption text now appears twice (once inside the original customContent rendering, once as
the new column's default cell text) — a minor, accepted visual duplication in exchange for not
risking the silent-drop path.

**Discovered:** 2026-08-20, a workflow-tracking project (`ProductNumberWorkflow.ProductNumberWorkflow_Overview`,
`dgRuns` datagrid, `RunStatus` pill column), rehearsed before execution per
`skills/learned-mdl-preflight.md`.

---

## BUG-98: `calculated by` on an attribute is silently dropped at write time — the attribute is stored as a plain stored value, BSON-verified

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: alter entity add attribute Lbl: String(50) calculated by ProbeMod.CalcLbl -> describe shows 'calculated by ProbeMod.CalcLbl'; docker check 0 errors. Note: runtime value not evaluated.

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: statically: `describe` shows `calculated by Shop.L98_Calc`, `show callers` lists the entity, 0 errors. The runtime value was not retested. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

**RESOLVED (≤v0.21.0) — retested and archived 2026-09-14, see [archive-resolved-2026-09-14.md](archive-resolved-2026-09-14.md) and [mxlabs-v0.21.0-retest-2026-09-14.md](mxlabs-v0.21.0-retest-2026-09-14.md).**

---

## BUG-109: `JUMP TO` inside a boundary-event body writes a Jump with no Target, named after its own target

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: interrupting boundary event timer { jump to A; } in user task: describe reads back jump to A; docker check 0 errors (no CE0495/CE6680).

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: `JUMP TO` in a boundary-event body: 0 errors, no CE6680. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

> **Upstream status 2026-10-30 (from the mxcli changelog/source; not yet retested):** CHANGED in v0.29.0: "an interrupting boundary path ends with an End, as Studio Pro writes it". Retest the `jump to` workaround.

> **NO LONGER REPRODUCES on v0.24.0 / Mendix 11.13.0 — retested 2026-09-26 (a card-disbursement requirements-driven build).** An **interrupting** boundary timer whose body calls a microflow and then does `jump to <earlier activity>;` passes `check --references`, `exec` and native `mx check` at 0 errors, and `DESCRIBE WORKFLOW` reads back a real jump to that activity — not a jump named after it. The same boundary ending in `end workflow comment '…';` also builds clean. Upstream `825873d6` (in v0.21.0) fixed the jump-named-after-its-target defect (`learned-workflow-patterns.md` §25); v0.21.0–v0.23.x were not retested for this shape. The dangling-target half (#1005) is a separate shape and was not part of this retest. Skills updated: `workflow-structure-rules.md` §11, `learned-workflow-patterns.md` §19.

**Severity:** High — the only legal terminator for an interrupting boundary event is unusable
**mxcli version:** v0.20.0 (2026-08-28)
**Mendix version:** 11.14.0
**Discovered:** 2026-09-03, workflow construct probe on a blank scratch app
**Reproducible:** yes, 100%

```sql
USER TASK A 'A' PAGE Probe.WF_TaskPage OUTCOMES 'Done' { }
  BOUNDARY EVENT INTERRUPTING TIMER 'addDays([%CurrentDateTime%], 3)' { JUMP TO A; };
```

`mxcli check --references` passes, `exec` writes, `DESCRIBE WORKFLOW` reads it back as
`jump to A;`. Native `mx check`:

```
[error] [CE0495] "Duplicate name 'A'." at User task 'A', Jump 'A'
[error] [CE6680] "The 'Target' property is required." at Jump 'A'
```

The generated Jump activity is *named* after its target instead of *pointing* at it, so it
collides with the target and carries no `Target`.

**Scope — the same statement is fine elsewhere.** `JUMP TO A;` inside a **user-task outcome**
writes correctly and passes `mx check` with 0 errors (verified in isolation). The defect is
specific to a boundary-event body.

**Consequence, combined with the grammar:** an **interrupting** boundary event cannot be
expressed correctly in MDL. Mendix requires its path to end in *End workflow* or *Jump to*
(CE0105 otherwise, which fires on an empty body); `END WORKFLOW`, `END`, `END FLOW` and
`END OF BOUNDARY EVENT PATH` are all parse errors as statements, and `JUMP TO` is this bug.
Non-interrupting boundary events are unaffected and work correctly.

**Also observed — the general case, 2026-08-31, v0.20.0 (`2026-08-28T13:22:53Z`), Mendix
11.13.0, filed as [mxcli#1005](https://github.com/mendixlabs/mxcli/issues/1005):** a
`jump to X` whose `X` matches **no activity at all** — anywhere in the body, not only inside a
boundary event — passes `check --references` and `exec`, and is stored as a `JumpToActivity`
whose own `Name` is `X` with `TargetActivity` also `X`: a jump targeting itself. Native
`mx check` then reports `CE6681 "It is not possible to jump to end activities or jump-to
activities."` — the wrong fault (jump legality) for the real one (unresolved reference); the
same code is Mendix's genuine verdict on a *forward* jump (`workflow-structure-rules.md`), so
check the target exists before reasoning about direction. Write-path, confirmed by `strings -n 3`
on the stored `.mxunit`, not by `DESCRIBE`. It is easy to hit because **mxcli names a
call-microflow activity after the microflow it calls** (`SUB_CheckPackageAvailability`, never
`callMicroflow6`), the grammar cannot name one explicitly, and `DESCRIBE WORKFLOW` emits jump
targets using the *source* model's names — so `describe → exec` reliably produces a dangling
target. Workaround: repoint every `jump to` at a real activity name before exec and gate on
native `mx check`; `learned-mdl-preflight.md` STOP #18. Same entry, two shapes — do not file
the general case separately from #1005.

---

## BUG-114: `ALTER PAGE ... REPLACE widget WITH {...}` re-scopes an inherited `ContentParams` reference to the page's OUTER data context — reproduced twice, independently, same project

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: replace txtInner (listview inside dataview) with ContentParams {1}=Label,{2}=Meta -> describe keeps inner scope; docker check 0 errors (no CE1613).

> **Upstream status 2026-10-30 (from the mxcli changelog/source; not yet retested):** FIXED in v0.22.0 (mendixlabs/mxcli#1076: REPLACE no longer binds the new widget to the wrong data context). The "FILED" note is stale. Retest once, then archive with BUG-118.

**Severity:** High — silent CE1613 build failure, and the app is DOWN until reverted
**Upstream:** FILED — https://github.com/mendixlabs/mxcli/issues/1076 (2026-09-09), from `bug-logs/pending-github-issues/bug114-alter-page-replace-rescopes-to-outer-context.md`; carries BUG-118 as reproduction 2
**Discovered:** 2026-09-01, re-confirmed independently 2026-09-02, both on the same
dashboard-publishing migration project
**Reproducible:** Yes, twice, on two different widgets on two different pages
**Mendix version:** 11.12.1
**mxcli version when found:** v0.20.0

### Steps to reproduce
On a page with nested data-source scopes — an outer data view over entity `A`, containing a
selection-driven inner data view (or a gallery template) over entity `B` — where a
`dynamictext` widget inside the INNER scope binds `ContentParams` to an attribute of `B`:

```
ALTER PAGE Module.Page {
  REPLACE txtInner WITH {
    DYNAMICTEXT txtInner (Content: '{1} · {2}', ContentParams: [{1} = SomeAttrOfB, {2} = OtherAttrOfB])
  }
}
```

### Expected behavior
The replacement widget's `ContentParams` resolve against `B` (the enclosing data view's
context), same as the original widget it replaces — `DESCRIBE PAGE` prints exactly this.

### Actual behavior
`mxbuild` refuses to deploy: `CE1613 "The selected attribute 'Module.A.SomeAttrOfB' no longer
exists."` — the reference was silently re-scoped to `A`, the PAGE's outermost data context, not
`B`, the widget's actual enclosing context. `mxcli check --references` and the exec itself both
report success; `DESCRIBE PAGE` immediately afterward prints the MDL back correctly, with the
right attribute names in the right position — the corruption is invisible to every mxcli-side
read. It surfaces only at `mxbuild`/Studio Pro load time, by which point the running app is down
(the previous build's `app/deployment/` gets overwritten by a build that then fails).

**Both confirmed occurrences, for corroboration:**
1. `txtPreviewPeriod` on a `Version_View`-style page, inside a selection data view over
   `DashboardVersion` nested in a page-level data view over `Dashboard`. `ContentParams: [{1} =
   PeriodLabel]` re-resolved to `Dashboard.PeriodLabel` (does not exist) instead of
   `DashboardVersion.PeriodLabel`.
2. `txtVersionMeta` on a `Dashboard_Detail`-style page, same shape: a gallery template's
   dynamictext, `ContentParams: [{1} = SizeLabel, {2} = UploadedAt]`, re-resolved to
   `Dashboard.SizeLabel`/`Dashboard.UploadedAt` (neither exists on `Dashboard`) instead of the
   gallery's own row entity.

### Root cause (inferred)
`REPLACE`'s attribute-reference resolution appears to walk up to the page's outermost bound
entity rather than the widget's own immediate enclosing data-source scope — plausible if the
replace operation reconstructs the widget against the PAGE's top-level binding context rather
than diffing it in at its actual tree position.

### Workaround
Never `REPLACE` a widget that carries `ContentParams` referencing anything below the page's
outermost data view. Two narrower routes both work:
- If only the surrounding text/template needs to change and the SAME attribute stays bound,
  `SET Content = '...'` alone (leaving the existing `ContentParams` untouched) is unaffected by
  this bug — confirmed working, occurrence 1's actual fix.
- If the attribute reference itself must change (a genuine rebind, not just rewording), no
  narrower ALTER PAGE form exists today — `SET ContentParams = [...]` is rejected at parse
  entirely (not a MDL044/CE0117 case — a hard syntax error, no such settable property), and
  per-index forms (`ContentParams[0] = ...`, `ContentParams.0 = ...`) are rejected the same way.
  This needs Studio Pro.

### Recommended upstream fix
`REPLACE`'s attribute-reference resolver should bind against the widget's actual position in the
page tree (its nearest enclosing data source), not the page's outermost one — and `mxcli check`
should catch this class of mis-scope BEFORE exec, the same way it already catches other
reference errors, rather than deferring entirely to `mxbuild`/Studio Pro after the write has
already landed and the running app has already gone down.

### Root cause located (merge review 2026-09-07, mxcli source at v0.20.0 and HEAD `191a0c9`)
`ALTER PAGE REPLACE` (and INSERT BEFORE/AFTER) resolves the new widgets against
`mutator.EnclosingEntity(target)`, whose walk takes an entity only from a `DataSource` doc with
an `EntityRef`. A selection-driven data view is written as `Forms$ListenTargetSource` with **no
`EntityRef`** (occurrence 1), and a gallery/DataGrid 2 over a microflow, nanoflow or
`EntityRef`-less association contributes nothing either (occurrence 2) — so the walk skips the
target's real scope and keeps the page-level data view's entity. Confirmed against the code, not
inferred from symptoms. **BUG-118 is the same defect on a page with no outer data view** (the
context comes back empty instead of wrong: `<unbound>`, CE0402) and travels with this entry as
its second reproduction. Still unfixed at HEAD; the release notes through 0.19.0 carry nothing
for it.

---

## BUG-119: the bundled `write-nanoflows.md` skill teaches a `SHOW MESSAGE` grammar the shipped binary rejects, and `mxcli syntax` documents the activity nowhere

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: create nanoflow with 'show message 'hello' type Warning;' -> created, docker check 0 errors; bundled write-nanoflows skill now uses TYPE suffix form (0 level-first occurrences); level-first still rejected as before. Note: grammar unchanged but skill corrected; syntax microflow.logging documents show message.

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: `show message` builds at 0 errors. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

**Severity:** Medium — an agent that finds the skill and follows it gets a parse error and reasonably concludes the activity does not exist. That conclusion made it into this toolkit and stood for three weeks.
**mxcli version:** built from source at `4b58b89` (2026-08-26)
**Mendix version:** 11.13.0
**Discovered:** 2026-09-04 (a Mendix workflow-and-agents POC project)
**Reproducible:** yes, deterministic

Three separate defects, one activity:

1. **The bundled skill is wrong.** `.ai-context/skills/write-nanoflows.md` (installed by
   `mxcli init`, so it cannot be fixed downstream) uses the level-first form
   `SHOW MESSAGE WARNING 'text';` **seven times** — lines 104, 224, 276, 278, 299, 401, 513.
   None of them parse:

   ```
   line 3:23 extraneous input ''nanoflow level-first form'' expecting ';'
   ```

   Confirmed in nanoflows *and* microflows. The shipped grammar is
   `show message <string-expr> [type Information|Warning|Error];` — severity **after** the text.
   `type Success` parses but is silently stored as `Information` (pre-existing finding, still
   true). There is no `blocking` modifier.

2. **The binary embeds examples of the same rejected grammar.** `strings ./mxcli` yields
   `SHOW MESSAGE ERROR 'Incorrect username or password.'` and `SHOW MESSAGE SUCCESS '…'`.
   Anyone probing the binary for evidence finds the wrong form first.

3. **`mxcli syntax` documents the activity in neither form.** Checked `microflow`,
   `microflow.show-page`, `microflow.logging`. `HELP` mentions `ShowMessageAction (show message)`
   in a list of action types, with no grammar. So documentation cannot answer the question and
   the parser has to be probed — which is the general lesson written up as
   `skills/retesting-learned-rules.md`.

**Fix wanted:** correct the seven lines in the bundled skill to the `type <Level>` suffix form,
or accept the level-first form in the grammar; and add `show message` to `mxcli syntax microflow`.

**Related, and now retired here:** the CE0720 rule (`show message` in a *microflow* corrupts and
must be wrapped in a nanoflow) **does not reproduce** on this binary — see
`skills/learned-microflow-patterns.md` §show message for the retest and its evidence.
---

<!-- Harvested from a topbar-titled portal project 2026-09-07. Renumbered AGAIN at merge (2026-09-07) to
     BUG-120..126: the branch took 113..119 from a master that had since taken them itself — the
     merge-queue rule (write BUG-DRAFT-<slug>, the merger numbers) exists for exactly this. Renumbered from that project's local
     109/110/111 into this sequence; see the numbering note in that project's log. -->

---

## BUG-122: `ALTER PAGE … SET PageSize` fails on a DataGrid 2 that `CREATE` accepted

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: alter page set (PageSize: 50) on dg1 -> Altered page; describe shows PageSize: 50.

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: `set (PageSize: 50)` on a DG2 prints `Altered page`. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

> **CONFIRMED STILL OPEN on v0.21.0 — verified 2026-09-14: `CREATE PAGE` accepts `PageSize: 20` on a DATAGRID; `ALTER PAGE { SET PageSize = 10 ON grid; }` still rejects the identical property with `Error: failed to set: failed to set PageSize on grid: pluggable property "PageSize" not found`.** See [mxlabs-v0.21.0-retest-2026-09-14.md](mxlabs-v0.21.0-retest-2026-09-14.md).

**Found:** 2026-09-07, script `87b`, mxcli against Mendix 11.13.0.

`create or modify page` accepts `PageSize: 20` on a `datagrid` widget and writes it — the grid
demonstrably paginates at 20 in the running app. The `ALTER PAGE` path rejects the same property
name on the same widget:

```
alter page Common.RunRegister { set PageSize = 10 on dgApprovalRuns };
→ Error: failed to set: failed to set PageSize on dgApprovalRuns:
  pluggable property "PageSize" not found
```

So the two write paths resolve pluggable-property names from different tables. `mxcli check
--references` passes the script clean — the failure only appears at exec.

**Aggravating:** mxcli is not transactional across statements, so the failing `set` aborted the
script with the *second*, unrelated statement (a `dynamictext` `Content` change on another page)
never applied. A one-line property tweak therefore leaves a two-page script half-done.

**Also note:** `DESCRIBE PAGE` does not round-trip `PageSize` at all — the property is absent from
the dump — so you cannot read the current value back out of the model to confirm what you set.
Same on v0.24.0 for a **list view inside a snippet**: `describe snippet` omits `PageSize: 20`
although the unit's BSON holds it (int32 20) and the page renders 11 of 11 items with no "Load
more" (a card-disbursement requirements-driven build, 2026-09-25). Confirm from the unit or by
counting rendered items.

**Workaround:** re-emit the whole page with `create or modify page`, changing only the one value.
That is what `87b` does, and why a two-value edit is a 190-line script.

**Related:** MDL-WIDGET16 (DataGrid 2 stores no column names). Same underlying cause: the DG2
pluggable-widget property surface that mxcli exposes on create is not the surface it exposes on
alter.

---

## BUG-126: `ALTER PAGE … SET Label` reports success and discards the value

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: alter page set (Label:'New Label') on tbName -> describe shows Label: 'New Label'. Note: textbox only.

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

## BUG-140: full page regeneration never wires a parameterized microflow datasource on a top-level `dataview` — only implicit binding through nesting works

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: dataview datasource: microflow DS_OrderOfLine(Line = $Line) -> describe shows datasource with argument; docker check 0 errors. Note: named Param = $x syntax.

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: `describe` shows `microflow Shop.DS_OrderOfLine(Line = $Line)`, 0 errors. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

> **Upstream status 2026-10-30 (from the mxcli changelog/source; not yet retested):** CHANGED in v0.25.0 (ako/mxcli#533, #751): datasource arguments are named `Param = $x` only; a positional argument is an error. Retest in the new syntax.

*(number assigned at merge — 140 taken deliberately, clear of the 127+ block another branch was
numbering the same day)*

**Severity:** High — silent; `mxcli check --references` and the exec's own "Created page" both pass, only native `mx check` (CE1571) catches it
**mxcli version when found:** v0.18.0 (open as of v0.18.0; not yet retested on v0.20.0)
**Mendix version:** 11.13.0
**Discovered:** 2026-08-21, an approval-workflow conversion project — 15 native-Workflow "station task" pages, each needing a dataview scoped to a lookup microflow keyed by the page's `WorkflowUserTask` parameter plus a per-page enum literal
**Reproducible:** yes — a full 15-page rebuild without nesting produced `CE1571` on all 15; a disposable throwaway page isolated nesting as the fix

### Summary

A `dataview` whose `DataSource: microflow X` requires **any** parameter cannot have that
parameter wired by a full `create or modify page` regeneration, when the dataview is a direct
child of the page body (not nested inside another dataview/snippet). Confirmed even when the
page is reproduced **byte-for-byte identical to its own pre-existing, working original** — no
edits at all — native `mx check` still throws `CE1571 "No argument has been selected for
parameter '...' and no default is available."` for every such parameter. `mxcli check
--references` and the exec's own "Created page ..." success message both stay silent; this is
caught only by a real native `mx check` (or Studio Pro's own error pane).

### What does NOT fix it

- Adding an explicit `Params: { Param: $value }` clause on the dataview: `mxcli check` accepts
  this syntactically (no error), but the writer still drops the mapping — native check still
  fails identically.
- Using an enum literal as a `Params:` value (e.g. `Params: { StationKey:
  Approval.StationKey.WFST010 }`): rejected outright by `mxcli check` itself
  (`mismatched input 'Approval' expecting VARIABLE`) — `Params:` accepts only `$variable`
  references, never literals, on any binding.
- Reducing the microflow to a single parameter, while keeping the dataview a direct child of
  the page body: still fails. Parameter *count* is not the variable — nesting is.

### What does fix it — implicit binding through nesting

The writer *can* wire a microflow-datasource dataview's parameter, but only when the dataview
is nested one level inside another dataview/snippet whose own current-object type exactly
matches the microflow's sole parameter type, and the inner dataview has **no** `Params:` clause
at all:

```
dataview dvOuter (DataSource: $PageParam) {
  dataview dvInner (DataSource: microflow Module.SingleParamMicroflow) {
    -- $currentObject here is whatever SingleParamMicroflow returns
  }
}
```

`SingleParamMicroflow` must take exactly one parameter, of the same type as `$PageParam`
(or whatever the outer dataview's current-object type is). If the real business logic needs
more inputs than that one type provides (e.g. an enum literal that varies per page instance),
write a thin single-parameter wrapper microflow that hardcodes the rest internally via a normal
`call microflow` expression — enum literals *are* valid inside a microflow body, just never
inside a page's `Params:` clause.

Verify the mechanism on a disposable throwaway page first (create it, native `mx check`, then
`DROP PAGE` it) before rolling out to real pages — a clean throwaway page next to N still-broken
real ones in the same `mx check` run isolates the fix from everything else in flight.

### Relationship to other bugs

Same failure signature and root category as BUG-95 (`show_page` action ignoring the named
variable, defaulting to `$currentObject`) and the "snippetcall doesn't auto-infer Params on
full regen" / "`ALTER PAGE REPLACE` silently unbinds `Attribute:` shorthand" findings in
`skills/learned-datagrid-customcontent-binding.md` — all are instances of mxcli's writer
silently failing to wire a parameter/argument mapping that Studio Pro's own GUI always forces
the user to complete, while `mxcli check` has no way to see the gap. Distinct from BUG-56
(DataGrid2 *datasource* parameterized-microflow binding, resolved v0.17.0, archived) — this is a
plain `dataview`, not a DataGrid2 grid.

### Workaround

Use the nesting pattern above. Do not attempt a third variation of the `Params:` clause on a
non-nested dataview — the defect is structural (a missing implicit-binding pass for top-level
dataviews), not a syntax problem.

---

## BUG-144: `create user role` writes a role without `CheckSecurity`, `GUID` and three other keys — mxbuild then skips that role's security consistency check

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: create user role ProbeStaff (ProbeMod.Staff) -> describe/show: CheckSecurity true; security unit holds CheckSecurity/GUID/Description/ManageableRoles/ManageUsersWithoutRoles for all 3 roles; docker check 0 errors.

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: `create user role` writes `CheckSecurity: true`. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

> **Upstream status 2026-10-30 (from the mxcli changelog/source; not yet retested):** FIXED in v0.26.0 (mendixlabs/mxcli#1373: full property set; old roles get a GUID from `$ID`); `describe user role` states `CheckSecurity` since v0.27.0 (#1427). Retest the CheckSecurity value, then archive and retire the fixup script.

**mxcli:** v0.24.0 (`mdl/backend/modelsdk/security_write.go`, `AddUserRole`) · **Mendix:** 11.13.0 ·
**Not filed upstream.**
**Discovered:** 2026-09-25, a card-disbursement requirements-driven build.
**Reproducible:** yes. BSON decode of the project security unit, comparing the template's
`Administrator` with five mxcli-created roles, plus `SHOW USER ROLES` before and after a patch.

A new user role is written with `$ID`, `$Type`, `Name`, `ModuleRoles` and `ManageAllRoles` only.
Studio Pro also writes `CheckSecurity`, `GUID`, `Description`, `ManageableRoles` and
`ManageUsersWithoutRoles`. The missing keys have three effects:

1. `SHOW USER ROLES` reads "Check Security: No", and mxbuild skips the per-role consistency check.
   A "role has no access" error cannot appear for any role mxcli created, so a clean build proves
   less than it seems to.
2. The role has no `GUID`, and the runtime keys `System.UserRole` on it.
3. `drop` + `create` gives the role a new identity. A re-runnable script must use
   `create or modify user role`.

**Workaround used.** A post-exec fixup adds the missing keys, using `GUID = $ID` (mxcli's convention
for elements it creates). It is idempotent and never touches a role that already has the keys.
After it ran, mxbuild reported 0 errors, a second exec kept the patch, and sign-in was proven per
role at runtime. A unit patch sits outside exec.sh's gate, so run the fixup's check after every
exec that touches security. The fix belongs upstream in `AddUserRole`.

---

## BUG-147: `check --references` and `exec` disagree about documents the same script creates — a forward `call microflow` passes check and half-applies at exec; an `ALTER PAGE` naming something created earlier in the script is refused before exec

> **RESOLVED (FIXED on v0.33.1) — retested 2026-12-01 on mxcli v0.33.1 / Mendix 11.12.0 (Linux, scaffolded test project).** Evidence: (a) forward call microflow Caller->Callee in one script: both created, 0 errors; (b) alter page naming page+microflow created earlier in same script: check passes, exec applies, docker check 0 errors.

> **Fixed in v0.32.0-374 (retest 2026-11-20, Mendix 11.8.0)**: a forward `call microflow` to a flow created later in the same script: both created, 0 errors. On an older mxcli the entry below still applies. Record: [mxcli-v0.32.0-retest-2026-11-20.md](mxcli-v0.32.0-retest-2026-11-20.md).

**mxcli:** v0.24.0 · **Mendix:** 11.13.0 · **Not filed upstream.**
**Discovered:** 2026-09-25 and 2026-09-26, a card-disbursement requirements-driven build. Each
direction was hit three times.
**Reproducible:** yes.

**(a) A forward call passes check and fails part-way through exec.** Take a microflow that calls
one defined **later** in the same script. `check --references` passes it. `exec` writes every
statement before the caller, then refuses the caller with "defined later in this script — move
its create statement before this one" or "microflow not found in the project". On one run the
partial application then failed mxbuild with CE0117 ×8. exec.sh's snapshot restored the model; a
bare `mxcli exec` leaves the partial model in place. **Rule: callees before callers, in every
script.**

**(b) An `ALTER PAGE` that names something the same script creates is refused before exec.**
`check --references` resolves an `ALTER PAGE`'s target page, and the microflow or nanoflow behind
a re-pointed action, against the model **before the script runs**. So a script that creates page
B (or microflow M) and then alters page A to link to it is refused, although exec would apply it.
exec.sh runs that check first, so the whole script is refused. **Rule: split it into a create
script and an alter script.** The second depends on the first, and its header says so.

**Expected.** `check` should resolve references in script order, against the model plus
everything created earlier in the script. `exec` should validate forward calls before writing
anything.

---
