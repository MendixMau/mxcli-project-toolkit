# Workflow Structure Rules — what the Mendix engine accepts, stated for an MDL author

**Applies to:** any mxcli project designing, extending or reviewing a Mendix native Workflow.
**Purpose:** the platform rules a workflow must satisfy *regardless of tool* — where a path may
end, what a boundary event or event sub-process may contain, how many outcomes an activity
needs, who a task may target, which edits break running instances. `learned-workflow-patterns.md`
is the MDL syntax and the mxcli defect record; this file is the shape the model must have before
any syntax is written. Read this at design time (architecture blueprint, module brief) and again
when a Studio Pro error code in §10 shows up after a clean `mxcli check`.

**Source:** the Mendix MCP team's `workflow-common` / `workflow-update` skills (received
2026-09-02), written for Studio Pro's model-SDK lane (`Workflows$…` types, `ped_update_document`).
Translated here to construct names an MDL author sees; the SDK mechanics were deliberately dropped
— this toolkit keeps MDL and the CLI as the writing path. **What is NOT verified here:** that mxcli
can express every construct below. §11 says which forms are proven in MDL and which are not — a
rule in this file is a constraint on the *model*, never evidence that a given MDL form exists.
Probe with `mxcli check` before relying on an unproven form (`learned-workflow-patterns.md` §11
is the methodology); where it fails, flatten to the happy path and hand-add in Studio Pro.

**Where this file deliberately differs from that source** (a conflict is resolved toward what a
probe or a field run proved, never toward whichever text is newer):

- *Due dates.* The source lists "missing due dates" as an anti-pattern. This toolkit does not add
  a due date or a timer to a task with no SLA in the requirements — `learned-workflow-patterns.md`
  §19, a field finding from a 15-task approval module where a full-text search of the BRDs turned
  up no deadline language at all. Absence of an SLA is a legitimate "no timer" finding.
- *Targeting XPath form.* ~~The source writes role filters with the token
  `System.UserRoles = '[%UserRole_X%]'`; the form field-proven through mxcli is the three-segment
  path.~~ **Conflict withdrawn, 2026-09-03:** the token form was probed on mxcli v0.20.0 /
  Mendix 11.14.0 and passes `check`, `exec` and native `mx check`. Both forms are proven; the
  source was not wrong. §6.
- *Empty-outcome scope.* Extended here to call-microflow-returning-enum and AI agent task, and
  separated from the dead-branch smell it was being confused with — §5.

---

## 1. Every path ends exactly once

A flow is a list of activities. **Nothing may follow a terminal activity**, and a path counts as
ended when its last activity is one of:

- an explicit end — *End workflow*, *Jump to*, or the path-specific ends in §2/§4;
- an outcome-bearing activity (user task, decision, call microflow) **every** outcome of which is
  itself ended, recursively.

Two failures this prevents, both invisible to `mxcli check`:

- **Unreachable activity** (CE6689): an activity written after an *End* or *Jump* in the same
  flow. In MDL this is any statement after the branch that terminated — move it inside the
  branch that should reach it (`learned-workflow-patterns.md` §11), or into an event
  sub-process if it is cancellation logic (§3).
- **Multiple ends**: force-appending an *End* to a flow whose last outcome activity already
  ends on every branch. If every outcome ends, the activity ends — do not add another.

The main flow is `Start → … → End`. New activities go after the start and before the end (or
before a *Jump*, when the main flow ends on one).

**A *Jump to* has one fixed target. It cannot return to whichever step sent it there.** So "every
failing step goes to one shared failure node, then retries the step that failed" is not a
workflow you can draw: the retry needs a different target for each step, and there is no
"return to caller". A five-app lab project (Mendix 11.15, mxcli v0.26.0) drew exactly that for
seven calls. The Stage 3 count (§12) refused it, and the redesign cost a resolution round plus a
resync of the blueprint and three BRDs. When one failure handler must serve N steps:

- put the step and its retry or attention loop in a **child workflow** that each step reaches
  through *Call workflow*. The child holds one handler, and its backward jumps stay inside the
  child, so every target is fixed;
- the child ends **normally** and writes its result on its own context (an outcome attribute).
  The parent reads it in a decision after the call. A sub-workflow returns nothing, and if it
  *fails* or is aborted, the parent fails too (Mendix docs, *Call workflow*). Failure must
  therefore be data, never an error;
- a jump in the parent aborts a running child (same page). Keep jumps in the parent to the
  points where no child is running.

The alternative, one copied tail per step, multiplied a 7-call parent to 21 calls and 43
decisions in that project's count. Count the child design and the copied-tail design (§12)
before you choose.

**Moving steps into a child workflow is a migration, not a refactor.** A field spike
(2026-11-02, Mendix 11.15, mxcli v0.28) took a 54-activity parent and extracted its
credit-check-and-contract loop into a child workflow: parent 54 → 36 activities, child 21, every task name,
caption, outcome and timer unchanged, mxbuild 0 errors. Then, on the first start with the new
definition:

- **Every instance paused inside the moved steps went `Incompatible`.** 5 of 7 waiting instances
  (all 5 inside the loop; the 2 waiting before it stayed `InProgress`). Nothing in the app's own
  UI showed they were stuck: the case page still showed the step as current. Decide *drain or
  migrate* before you deploy. Never let a demo or production environment find out.
- **Code that assumes one workflow per case breaks quietly.** A hand-off API that found "the open
  task of this case's workflow" stopped finding it once the task lived in the child: a simulated
  hand-off test went 9/9 → 2/9. Fixed by looking tasks up by case across parent and child
  (back to 9/9). Tests that count instances ("got 2, expected 1") fail too, though parent +
  child is correct. Search every app and report for that assumption first.
- **The workflow admin page has to know about children.** Before the fix it raised an error
  dialog. After it, every case inside the loop was listed twice (parent and child, unlabelled),
  and the headline counters double-counted. Show one row per case, with the child nested.
- **A per-step error pattern does not move into a child.** `call workflow` has no outcomes, so
  a "Close case" inside the child cannot end the parent: you need a decision after every call,
  which keeps the repetition. A per-step "Retry step" jump cannot cross the workflow boundary.
  Extract a *business* loop with one entry and one exit; leave the per-step technical-error
  tasks in the parent.

Journey numbers from that spike (pass/fail/invalid): J-06 68/0/4 baseline → 27/2/3 of 32
after the extraction → 67/1/4 after the task-lookup fix → 60/8/4 after the admin fix. The 8
failures after the admin fix sit on one tab, are **unexplained**, and were not rerun. Treat
the spike as proof of the risks, not of a finished migration.

## 2. Boundary events — type decides the terminator

A boundary event hangs on one parent activity. Only these can carry one: *wait for
notification*, single-user task, multi-user task, *call microflow*, *call workflow*.

| The request says | Type | Its path MUST end with |
|---|---|---|
| "cancel / abort the task if…", "time out and stop", "escalate and close" | **Interrupting** — aborts the parent | *End workflow* or *Jump to* (Jump may return to the main path) |
| "if it times out, go to <other task>" | **Interrupting** | *Jump to* the named target |
| "send a reminder while waiting", "log status during…", "notify but continue" | **Non-interrupting** — parent keeps running | *End of boundary event path* — waits for the parent to complete, then continues |

Wrong pairings are rejected by Studio Pro: an interrupting path ending in *end of boundary
event path*, or a non-interrupting one ending in *End workflow*. Decide the type **before**
writing the body; the terminator follows from it. Whether the task deserves a timer at all is a
separate question — `learned-workflow-patterns.md` §19: no SLA in the requirements, no timer.

**One interrupting boundary per activity, and a non-interrupting path cannot end the workflow.**
A second interrupting boundary on the same parent is `MDL-WF15` at `mxcli check` (CE6697
natively); `end workflow` inside a non-interrupting path is `MDL-WF08` (CE1844). So once a task
carries an interrupting cancellation timer, a second "abort on signal" trigger can be neither
kind of boundary. Field case (a card-disbursement requirements-driven build, mxcli v0.24.0,
2026-09-26): the design wanted an API call to notify a boundary on a task that already had an
interrupting timer; both routes were refused at check time, and the API completed the task
directly instead. Pick the second trigger's mechanism — task completion, or an event
sub-process (§3) — before scripting either boundary.

## 3. Event sub-processes — cancellation lives outside the main flow

An event sub-process is a **sibling of the main flow, not part of it**. It has its own flow,
which begins with exactly one start event, of one of four kinds: {notification, timer} ×
{interrupting, non-interrupting}.

- **Notification-triggered** — fired by the `NOTIFY WORKFLOW` microflow statement, matched on
  the *notification name*, not the sub-process name. The payload is visible inside.
- **Timer-triggered** — fired at `firstExecutionTime` (a workflow expression, §8; Studio Pro's
  default is `addDays([%CurrentDateTime%], 1)`). Only the **non-interrupting timer** may recur:
  `interval ≥ 1`, unit one of Minute/Hour/Day/Week/Month (Second and Year exist in the enum and
  are refused), `maxExecutions ≥ 2` counting the first fire. A value outside those bounds is
  refused, not rounded — say so, offer the nearest legal value, never report it as applied.
- **Interrupting** cancels the main flow *and every other running sub-process* first, then
  runs. Use for abort/override. **Non-interrupting** runs in parallel: notifications, audit,
  monitoring.

Hard constraints: one live instance per defined sub-process (a second trigger returns `false`
and starts nothing); the workflow stays *In Progress* until the main flow **and** every active
sub-process have ended; no nesting; jumps never cross between the main flow and a sub-process
or between two sub-processes (within one: jump to its start aborts and re-arms, jump to its end
completes). A sub-process sees the context object, its own variables and the trigger payload —
**not** main-flow variables or decision outcomes; read from the database or pass it in the
notification. The sub-process flow ends by §1's rule; *end of boundary event path* is never
legal inside one — that activity belongs to §2 only.

Replacing the start event (timer ↔ notification, interrupting ↔ not) is a remove-then-add;
removing the start event *alone* leaves an invalid sub-process. Ask which the user meant —
change the trigger, or delete the whole sub-process. A recurrence does not survive the switch
to an interrupting timer; say that it is lost.

Naming: `ESP_<Purpose>`.

## 4. Parallel split — branches end locally, never the instance

- At least **two** paths (CE1845 below that).
- No *End workflow* anywhere inside a branch, at any depth — including outcomes of a user task
  nested in the branch (CE1844).
- No *Jump to* inside a branch (MW0012), and a jump placed under a split may never target
  *End workflow*.
- Each branch closes with *end of parallel split path*.

> **mxcli does not emit that terminator — and nothing in the toolchain tells you.**
> (Confirmed 2026-09-14 against Studio Pro controls, mxcli v0.21.0 / Mendix 11.13.0.)
> A scripted `PARALLEL SPLIT` passes `mxcli check --references`, `mxbuild --target=deploy`,
> native `mx check` **and** a `DESCRIBE WORKFLOW` round-trip with every task correctly nested
> — and then the runtime skips every path in the same millisecond, because a path with no
> terminator has no resolvable continuation. On a 16-station approval workflow this silently
> voided 8 stations with no error anywhere.
>
> The MDL grammar has **no keyword** for the terminator, so this is not a script that can be
> written correctly. Either add one node per path by hand in Studio Pro (a palette drop; the
> node has no outbound references), or patch the `.mxunit` BSON directly —
> `bin/wf-add-path-terminators.py` is that pass, and `learned-workflow-patterns.md` §23 is how
> to operate it, including the part that bites: **any later script that rewrites the workflow
> drops the terminators again.** **Count paths, not
> branches** — a nested split needs terminators for its inner paths too.
>
> Verify a split with a **live run** and `system$workflowactivity`. Both build gates pass the
> broken model and the fixed model identically, so a green build is not evidence in either
> direction. See `learned-workflow-patterns.md` §18.

"End the workflow from inside a branch" is not expressible; end the branch and model global
cancellation as an interrupting event sub-process (§3). Before flagging a missing split, read
`DESCRIBE WORKFLOW` — `learned-workflow-patterns.md` §18.

**Ad-hoc sub-process (public beta, from Studio Pro 11.18).** Its activities run independently, in
any order, as often as needed, or not at all, so the order of the flow no longer enforces a business
rule. Before you use one, write the invariants down (who may act, four-eyes, which outcomes are
allowed in which state) and enforce each one in the task logic or its access rules, not in the shape
(#891). Sources: [release notes](https://docs.mendix.com/releasenotes/studio-pro/11.18/),
[Ad-Hoc Sub-Processes](https://docs.mendix.com/refguide/workflow-ad-hoc-sub-processes/).

## 5. Outcomes

- A single- or multi-user task always has **≥ 1** outcome; a parallel split **≥ 2**. A request
  to "remove all outcomes" removes the extras and keeps the minimum.
- **A lone outcome carries no body.** When an activity has exactly one outcome, the activities
  belong after the activity in the parent flow, not nested inside the outcome. That is the rule
  behind the CE1876 inconsistency noted in `learned-workflow-patterns.md` §6: the single-outcome
  form that passes is the empty block.
- **Every enumeration-branching activity carries one outcome per value *plus* an Empty path.**
  This holds for all three: the *decision* activity, a *call microflow* returning an enum, and
  the *AI agent task*. Enum outcome values are fully qualified: `Module.Enumeration.Value`; the
  Empty outcome carries no value. Route Empty somewhere sensible — usually a user task that
  supplies the missing value.

  The failure: an entity attribute left unassigned reaches a decision with no Empty branch and
  the instance **stalls with no error** — it is not an exception, the token simply has nowhere
  to go, so it surfaces days later as "the workflow is stuck" with a green model behind it.

  Do not confuse *outcomes* with *outcome bodies*. `learned-workflow-patterns.md` §16's
  dead-branch smell is about an outcome whose **body** is empty and pointless; it is not
  licence to omit the outcome. Declare every value, leave the bodies you do not act on empty.
- A *call microflow* branches on what the microflow returns: void → no outcomes; boolean → two;
  enumeration → per the rule above.
- An **AI agent task** may only carry `BooleanConditionOutcome`, `EnumerationValueConditionOutcome`
  or `VoidConditionOutcome`, its outcomes must mirror the companion microflow's return values
  exactly, and it may have outcomes at all only once that microflow is assigned. Re-generate the
  outcomes whenever the microflow's return type changes.

## 6. User targeting — derive it from the sentence, then confirm

| The request says | Mechanism |
|---|---|
| a role or attribute is named ("managers", "admins", "active reviewers") | XPath over users, filtered on role |
| a noun *performs the action* ("the manager approves", "team lead signs off") — the subject **is** the target | XPath over users — a role in an approval sentence is targeting, not colour |
| "HR **or** manager can approve" | **one** task, one XPath with `or` — never two tasks |
| a workflow *group* is named ("the Finance group") | XPath over `System.WorkflowUserGroup` |
| conditional logic ("the employee's direct manager") | targeting microflow returning `List of System.User` (or of groups) |
| the assignee is **data on the record**, not a rule ("the person nominated on the request", "whoever the requester picked") | **either** a targeting microflow returning the nominee as a one-element list (proven, §11), **or** no targeting + an *On created* workflow event handler. See "Assignment carried in data" below |
| nothing is said | **ask** — `interview-protocol.md`. The MCP team's default is "no targeting, never guess"; in this toolkit the silence is a gate question, and *no targeting* is the recorded `ASSUMED` answer only when the user says "you decide" |

Two rules that do not depend on the mechanism:

- **An empty targeting result fails the instance.** XPath or microflow returning zero users or
  groups is a runtime error, not an unassigned task. Every user task needs an error handler —
  a *change workflow state* (abort / restart / recovery) plus a log line — or a targeting
  expression that provably cannot be empty (an `or` with the Administrator role is the toolkit's
  usual guard, `learned-workflow-patterns.md` §5).
- Prefer **group** targeting for team work: membership is evaluated live, user targeting is
  snapshotted at task creation. Turn on *auto-assign when targeting yields one user* where the
  logic guarantees exactly one.

**Assignment carried in data.** Where the legacy system stores *who* on the record rather than
deriving it from a role, the four mechanisms above all fit badly — XPath and targeting microflows
answer "which users match this rule", and the answer here is "the one this row names". The
supported shape is: targeting = **none**, plus an *On created* handler on the workflow (the
`onWorkflowEvent` slot, a sibling of the flow — not an activity in it) running a microflow that
reads the nominee off `$WorkflowContext` and writes the task's user association. Roles do not
disappear in that model, they become **eligibility**: keep the role check as a validation on
nomination, not as the targeting expression.

**The other supported shape, and usually the better one: a targeting microflow returning a
one-element list.** "Which users match this rule" and "the one this row names" are not different
questions to a targeting microflow — a microflow that reads the nominee off the context object and
returns `[that user]` is a faithful expression of assignment-by-data, and it is **proven in MDL**
(§11, targeting-microflow row) where the *On created* handler is **not writable from MDL at all** —
probed 2026-09-03, rejected at parse by a grammar that enumerates its own alternatives (§11). It is
reachable over MCP, as a per-task property rather than one workflow-level handler, but that needs a
live Studio Pro. Prefer the microflow
unless something specifically needs the handler. Two things fall out of it for free:

- **The empty-result rule above is satisfied structurally**, without a separate error handler. Write
  the resolver as a fallback chain — nominee if set, else the eligibility list, else a wide backstop
  with a `LOG WARNING` — and it cannot return zero users while any backstop user exists. It also
  tells you in the log when it degraded, which an XPath cannot.
- **One shared resolver, N thin wrappers.** Give the shared microflow a station/step key parameter
  and let each task call a one-line wrapper passing its own literal. Adding a station is then one
  wrapper, not a new rule.

The handler shape stays correct and stays documented — take it when the assignment must be written
onto the task *as a side effect* rather than merely computed, or when a probe shows the slot writes
cleanly from MDL. Recording either choice needs the sentence it came from, per this section's rule.

The failure this avoids: modelling a nominated assignee as an XPath over a role delivers the task
to *everyone* holding that role. On a 15-station process with ~700 nominations per station that is
not a near miss, it is a different application.

An unfamiliar role name ("vendor", "inspector") is still a role: target it and tell the user to
confirm the role exists — do not downgrade to no targeting because the word is unusual.

XPath syntax note: **both role-filter forms are proven from MDL** on mxcli v0.20.0 /
Mendix 11.14.0 (§11) — the MCP team's token `System.UserRoles = '[%UserRole_X%]'` and this
toolkit's three-segment path `System.UserRoles/System.UserRole/Name = 'X'`. The earlier "use the
three-segment form, the token is unprobed" instruction is withdrawn. Do not write a *two*-segment
path: that is the CE0161 this rule was built around (`learned-workflow-patterns.md` §5).

## 7. Multi-user tasks

Pick the decision method from the business rule, not the default: **consensus** (all agree),
**veto** (one dissent decides), **majority** (absolute > 50 % or relative), **threshold** (a
count or percentage — quorum), **microflow** (custom aggregation). Completion timing: *when the
outcome is known* (default — 6 of 10 cast and the majority is already decided) versus *when all
participants completed* (you need every response on record). A microflow decision method that
returns no outcome fails the instance — always return a default.

## 8. Expressions — two variables, nothing else

Workflow expressions (decision conditions, due dates, timer `firstExecutionTime`, wait-for-timer
delay, name/description parameters `{1}`, `{2}`) see exactly `$WorkflowContext` (your context
entity) and `$WorkflowInstance` (`System.Workflow`). `$currentUser`, `$currentSession` and any
microflow variable are **not** available — anything that needs them goes in a called microflow.
Non-string values are converted (`toString`, `formatDateTime`) before use in captions.

The failure, verbatim — these are the two forms agents actually write, and both are rejected:

```
$currentUser/Name                 ← WRONG. Not available in a workflow expression.
$Order/Amount                     ← WRONG. A microflow-style object variable; there is none here.
$WorkflowContext/Order/Amount     ← right: everything hangs off the context entity
$WorkflowInstance/DueDate         ← right: instance metadata
```

Anything genuinely needing `$currentUser` is a *call microflow*, which has it — **but a call microflow does not have `$WorkflowUserTask`.** Its scope is `$currentUser` plus whatever you pass in `WITH`, and what you can pass is `$WorkflowContext` / `$WorkflowInstance` only. See the *call microflow* row in §11.
`learned-workflow-patterns.md` §15 adds the mxcli-side limit: no bracketed association filter in
a decision expression — that is a microflow with a `RETRIEVE`.

**Compute, then branch.** A *decision* reads an expression on the context; it cannot call a
microflow. When the rule needs logic (a threshold, a lookup, a count), do not wrap it in a
microflow the decision calls. Write the result to a **Boolean (or enumeration) attribute on the
context entity** in a *call microflow* that runs earlier in the flow, then branch on it:

```
call microflow Mod.ACT_Review_Evaluate with ("Case" = '$WorkflowContext');   -- sets Case/NeedsSecond
decision decSecond '$WorkflowContext/NeedsSecond'
  outcomes true -> { user task ... } false -> { };   -- Boolean keyword form proven in §11 (BUG-76)
```

Three limits the same field run hit, none of which `check` explains well (mxcli v0.26.0, Mendix
11.15, one five-app lab project): (a) a microflow *called from a workflow* returns **Boolean, an
enumeration or nothing** (`learned-workflow-patterns.md` §6), so hand a computed value back by
storing it on the context entity, not through a `String` or entity return; (b) a decision's
condition is a Boolean or enumeration expression on `$WorkflowContext` or `$WorkflowInstance`
only, hence the stored attribute above; (c) a user task with a single outcome holds no
activities in that outcome (`MDL-WF02` / CE1876): put the call **after** the task (§5). A
"compute then branch" call microflow also needs its result attribute to exist before the
workflow script runs, so the entity script comes first.

## 9. Versioning — which edits break running instances

Relevant the moment a workflow is redeployed with live cases (migration cutover, any Stage 6+
change). **Safe:** adding activities to paths not yet executed; removing activities from the
path currently executing; reordering within an active path; changing properties (names,
microflows, pages, due dates, completion conditions); adding outcomes to a decision.
**Conflicting:** replacing the context entity; deleting the definition; removing the activity an
instance is *on*; introducing a parallel split into an active path; moving activities out of
their original scope. Conflicts surface per instance as *abort / restart / mark resolved* — plan
a *Jump to* based migration or accept the manual resolution, and rehearse against a copy with
in-flight instances before touching production. `learned-workflow-patterns.md` §14's recovery
note carries the same warning for a full regeneration.

An operator acting on a running instance also acts on its event sub-processes (§3), which is
easy to miss when writing the runbook for cutover:

| Operation on the workflow | Effect on each active event sub-process |
|---|---|
| Abort | stops permanently — it cannot be re-triggered |
| Restart | aborted and reset to waiting |
| Pause | halted, resumes when the workflow is unpaused |
| Error in the main flow | stops; resumes once the error is corrected |

## 10. Studio Pro error codes this file explains

| Code | Meaning | Section |
|---|---|---|
| CE6689 | activity unreachable — written after a terminal | §1, §3 |
| CE1844 | *End workflow* inside a non-linear path (parallel branch, or a non-interrupting boundary path — `MDL-WF08`) | §4, §2 |
| CE6697 | a second interrupting boundary event on one activity (`MDL-WF15`) | §2 |
| CE1845 | parallel split with fewer than two paths | §4 |
| MW0012 | *Jump to* inside a parallel branch | §4 |
| CE1834 | user task has no page | task page rules, `learned-workflow-patterns.md` §4. The page's parameter must be **`System.WorkflowUserTask`** — `System.UserTask` does not exist, and a page built against it never satisfies the check no matter how many times it is re-set |
| CE1876 | single-outcome shape | §5 |
| CE0161 | targeting XPath malformed | §6 |

`learned-workflow-patterns.md` §9 holds the MDL-side codes (CE7412, CE1571, CE0111, …).

## 11. MDL coverage — proven versus unprobed

**Do not trust the date on this table — check the binary.** Every row was established against a
specific mxcli build, and "proven" means proven *on or after* the version named in the row. Run
`mxcli --version` and `mxcli syntax workflow` before relying on a row; absence from `syntax` /
`HELP` is not evidence of non-support (`learned-workflow-patterns.md` §7), but a version below a
row's stated floor is evidence against it.

| Construct | MDL status — probed on **mxcli v0.20.0 / Mendix 11.14.0, 2026-09-03**; the rows Phase-7-shaped builds depend on were re-probed on **v0.21.0, 2026-09-09** and are marked |
|---|---|
| user task, outcomes, targeting XPath (**both** the three-segment path form and the `[%UserRole_X%]` token form), targeting microflow, call workflow, notify workflow | **proven**. Re-probed on **v0.21.0 / Mendix 11.14.0, 2026-09-09** — but see the two SIGNATURE rows immediately below, which are not about whether the construct writes and are how a clean `mxcli check` still yields a project that will not build |
| **a user task's `PAGE`** | **the page must take a `System.WorkflowUserTask` parameter — in addition to `$WorkflowContext` (`learned-workflow-patterns.md` §4 rule 1, CE7412 when either is missing) — never the context entity alone.** A page parameterised on the context entity only passes `mxcli check --references` completely clean, execs, and reads back from `DESCRIBE`; the native build then says *"The selected page 'X' should accept a parameter of type 'WorkflowUserTask', but expects parameters of types 'MOCProject' instead"*. Measured v0.21.0, 2026-09-09, on three tasks at once. The consequence for a plan: **the task pages are a prerequisite of the workflow row, not a later UI row** — build them first, or the workflow row cannot go green |
| **a targeting microflow's signature** | **it must accept TWO parameters — `System.Workflow` AND the context entity — in that order.** One parameter is the natural thing to write and it is wrong: *"should accept parameters of type 'System.Workflow' and 'MOC.MOCProject'. Instead the selected microflow expects 'MOC.MOCProject'"*. Again clean through `mxcli check`, caught only by the native build. Neither this signature nor the page's appears in `mxcli syntax workflow.user-task.targeting`, whose own example is `TARGETING MICROFLOW HR.GetApprovers` with no signature stated. Measured v0.21.0, 2026-09-09 |
| **multi-user task** — the activity itself | **proven**. Undocumented in `mxcli syntax workflow`; works anyway |
| **`JUMP TO <activity>`** inside a user-task outcome | **proven** |
| **`WAIT FOR TIMER '<expression>'`** and **`WAIT FOR NOTIFICATION;`** | **proven**. Both undocumented. **v0.26.0: the notification takes a name** (`wait for notification waitDone;`, the bare form still parses) and `NOTIFY WORKFLOW` needs `TARGET Module.Workflow.waitDone` (CE0166 / MDL-WF16 without). On v0.20.0 the name was a parse error |
| **boundary event timer, non-interrupting** | **proven**, with an **expression**, not an ISO period |
| ~~decision on a **boolean or free-text** outcome~~ | **RETRACTED 2026-09-03 — see the CORRUPTING row below.** This row read "proven on mxcli ≥ v0.18.0" and it was wrong: BUG-76's v0.20.0 retest corrupts on a condition of literal `1 = 1`. The condition never mattered; the defect is in how the *outcome label* is written. Left visible with a strikethrough rather than deleted, because "a boolean decision is the safe kind" is the belief this table has to actively kill |
| call microflow, with or without parameters | **proven** — with two limits. (1) The `WITH` clause's **value must be quoted**: `WITH ("Ctx" = '$WorkflowContext')`. Unquoted (`= $WorkflowContext`) segfaults the binary, BUG-107. (2) **`$WorkflowUserTask` is NOT in scope here** — only `$WorkflowContext` and `$WorkflowInstance` are. Passing it is a **CE0117** that `mxcli check --references` passes completely clean; only mxbuild catches it. A microflow that needs the task looks it up by name off `$WorkflowInstance` through `System.WorkflowEndedUserTask`. Proven by sandbox A/B on a full project copy, 2026-09-04 — this corrects an earlier reading of §8 that treated *call microflow* as having the task |
| — | — |
| **decision on an enumeration** | **CORRUPTING — BUG-76**, of which this probe is a re-confirmation on 11.14 (first logged as BUG-108 before the older entry was found). BUG-76 is the general case: *every* `DECISION` with outcomes corrupts, whatever its condition reads. The enum case is the worse one — it has no writable spelling at all, since mxcli rejects both fully-qualified forms and accepts only the bare value that corrupts. Hand-add every decision in Studio Pro; never script one. Recovery: `DROP WORKFLOW`. **v0.24.0 (2026-09-26): guarded, not fixed** — the bare-value spelling is now refused before the write by `MDL-WF03`; forced through with `--no-check` it still writes the byte-exact `StorageLoadException` |
| **decision on a Boolean expression, `true`/`false` outcomes** | **proven on v0.24.0 / Mendix 11.13.0** (2026-09-26, a card-disbursement requirements-driven build): `decision N '$WorkflowContext/Attr = ''X''' outcomes true -> { … } false -> { };` passes check, exec and native `mx check` at 0 errors, and `DESCRIBE` reads the expression back intact. This is the keyword-outcome form only — the string-labelled `'1 = 1'` / `'OutcomeA'` repro of BUG-76 was not re-run on v0.24.0; run `learned-workflow-patterns.md` §8 Warning 1's repro before scripting any other shape |
| **parallel split**, incl. **nested** | **proven on v0.21.0 — with one mandatory post-exec step**, which is the whole of §4's warning above and `learned-workflow-patterns.md` §18. The structure writes correctly at any depth; the `EndOfParallelSplitPathActivity` that closes each path does not, and MDL has no keyword for it. Add it with `bin/wf-add-path-terminators.py <unit.mxunit> --apply` after this script **and after every later script that rewrites the workflow** (§23), then verify with a live run, never a gate. BUG-121; field-proven 8-of-16 → **16-of-16 stations, 6 concurrent**. This row read RETRACTED until 2026-09-14 |
| **forward `JUMP TO`** (target later in the flow than the outcome jumping to it) | **proven on v0.24.0 / Mendix 11.13.0 — this row taught CE6681 until 2026-09-26, and direction was never the platform rule.** Re-probed as an intended known-bad control (a card-disbursement requirements-driven build): `check --references`, `exec` and native `mx check` all 0 errors, and `DESCRIBE` reads the jump back with its real target. The CE6681 recorded here came from mxcli's jump-named-after-its-target defect, for which forward order was the broken case; upstream `825873d6` fixed it in v0.21.0 (`learned-workflow-patterns.md` §25). On a binary older than v0.21.0, jump backwards or hand-add. A CE6681 on a jump now means the target does not resolve — see the reject-path paragraph below the table |
| **boundary event timer, interrupting** | **proven on v0.24.0 / Mendix 11.13.0** (2026-09-26, a card-disbursement requirements-driven build): a body that calls a microflow and then ends in `end workflow comment '…';`, or in `jump to <earlier activity>;`, passes check, exec and native `mx check` at 0 errors, and the read-back shows a real jump with a real target — BUG-109 no longer reproduces. The path must still end in *End* or *Jump* (CE0105 on an empty body), and §2's one-interrupting-boundary rule applies. **Before v0.24.0: hand-add** — `end workflow` did not parse before the post-v0.22.0 nightly, and `JUMP TO` there was BUG-109 through v0.20.0 |
| **boundary event on notification** | **hand-add before v0.26.0** — the grammar admitted `{TIMER, INTERRUPTING, NON}` only. **v0.26.0: `boundary event interrupting notification` exists** (`learned-workflow-patterns.md` §19) |
| **event sub-process** (all four start kinds), recurrence | **hand-add** — no construct in the grammar, in any position |
| **multi-user decision method / completion timing** | **hand-add** — the activity is scriptable, its decision rule is not |
| **explicit `END WORKFLOW`, end-of-parallel-split-path, end-of-boundary-event-path** | **not expressible — and the "not needed" half of this row was wrong, corrected 2026-09-14.** MDL terminates by nesting and `mx check` accepts it, so the gap is invisible to every gate; the **runtime is not indifferent**. A parallel-split path with no terminator opens no task at all (BUG-121, repaired post-exec by `bin/wf-add-path-terminators.py`), and an empty outcome block meant to stop the instance rejoins the enclosing flow instead (§21 gap 2). One grammar gap, two silent runtime faults. **v0.26.0: the end-of-boundary-event-path marker is now written by mxcli itself; the parallel-split terminator is not re-probed.** Still true: **CE1844 cannot be triggered from MDL** — §4 governs the diagram and anything hand-added, not the script |
| **user-task `onCreatedEvent`** (the *On created* handler — the mechanism §6 names for assignment carried in data) | **not expressible in MDL, and this is grammar-level, not a docs gap.** The parser enumerates its own alternatives: after `PARAMETER` it accepts only `{BEGIN, EXPORT, DUE, OVERVIEW, DESCRIPTION, DISPLAY}`, and after a user task's `PAGE` only `;`. Four spellings probed (`ON CREATED CALL MICROFLOW`, `ON WORKFLOW EVENT`, task-level `ON CREATED`, `ONCREATEDEVENT`), all rejected at parse. **But it IS on the MCP write path** — `mxcli`'s `CreateWorkflow`/`UpdateWorkflow` payload carries `json:"onCreatedEvent"` on the *user-task* struct, beside `taskPage`, `outcomes` and `boundaryEvents`, and without `omitempty`. So it is a **per-task** property, not one workflow-level handler. End-to-end MCP write **not verified** — that needs a live Studio Pro. Treat as: hand-add in Studio Pro |
| **AI agent task activity** | **unprobed** — its model rules (companion microflow first, outcomes mirror its return values, Boolean/Enum/Void only) hold whichever tool writes it |

**Re-probed on v0.21.0, 2026-09-09, WITH A KNOWN-BAD CONTROL.** Four constructs a real approval
chain needs — user task with a targeting microflow, multi-user task, `CALL MICROFLOW` with a quoted
`WITH`, and a backward `JUMP TO` inside an outcome — all build clean on v0.21.0 once the two
signature rows above are respected. That result is only worth having because the same run included
the construct known to be broken: a scripted `DECISION` passed `mxcli check`, reported
`Created workflow`, and left the project **unopenable** —
`Mendix.Modeler.Storage.StorageLoadException: One or more invalid values were detected while
loading the project`, then `BUILD FAILED`. So BUG-76 is open on v0.21.0, and the probe can
distinguish a working construct from a broken one. **A probe with no known-bad control cannot tell
"it works" from "the probe is blind"** — this repo has already published one wrong conclusion for
exactly that reason (BUG-121, where a sequentially-built control only showed that a task looks like
a task).

**The one thing to take from this table.** `mxcli check` was **wrong on 5 of the 12 constructs
probed**. Three of them passed `mxcli check --references`, passed `exec`, and read back
correctly from `DESCRIBE WORKFLOW` — and were still broken under `mx check`, one of them
leaving the project unopenable. For workflows specifically, **a clean `mxcli check` is not
evidence of anything.** Run native `mx check` after every workflow write, before you believe it.

**Field run, 2026-09-14 — a shipped approval chain, mxcli v0.21.0 / Mendix 11.14.** The rows
above are probes. This is the first production workflow in this toolkit's record written
entirely from MDL and shipped: `WF_MOCApproval`, 14 activities over a project entity — Start →
user task *Initial review* → user task *Initial approval* → **multi-user task** *Expert
assessment* fanning to eight assessment topics → user task *Director approval* → End. Every
construct it uses is a *proven* row above, and it needed no hand-add in Studio Pro. Two
findings from building it that the probe rows do not carry:

**It has zero `DECISION` activities, and that is not a design preference.** BUG-76 is open, so
a four-stage approval chain with approve/reject at every stage was built with **outcomes on the
user tasks themselves** and no exclusive split anywhere. That is the shape to copy while BUG-76
stands: an approval chain does not need a `DECISION`, because a user task's outcomes already
branch. Reach for a split only where the branch is on *data* rather than on a human's answer —
and then hand-add it.

**A reject ends the workflow; it does not jump backwards — and `CE6681` describes the wrong
fault when you try.** The first task has nothing behind it, so a backward `JUMP TO` from its
reject outcome is a *dangling* jump: no valid target exists. `mxcli check --references` accepts
it, `exec` reports `Created workflow`, `DESCRIBE WORKFLOW` reads it back — and the native build
refuses with **CE6681**, *"not possible to jump to end activities or jump-to activities"*. That
message is about jump **targets**, so it sends you looking at the target's type; the actual
fault is that there is no target at all. The table's forward-`JUMP TO` row blamed the same
code on direction until 2026-09-26; on v0.24.0 a forward jump builds clean, so direction is not
a second cause. Read `CE6681` as **"this jump does not resolve"**, then check
whether a target exists before checking what kind it is. Design the reject path to *End* and
the question disappears.

**Targeting is a microflow per stage, never a role XPath, whenever roles are collapsed.** This
project mapped five approver populations onto one `Approver` user role, so
`[%UserRole_Approver%]` would have put every stage in every approver's inbox — an
all-green workflow that assigns the wrong people. Each stage got its own targeting microflow,
and each wrapper carries the platform's **two-parameter** signature (`System.Workflow` **and**
the context entity): one parameter passes `mxcli check` clean and the native build refuses it.

Probe result → update this table and `learned-workflow-patterns.md` in the same commit. A row
that stays *unprobed* is a legitimate "hand-add in Studio Pro" at build time, never a silent
omission from the module's checklist.

## 12. Before you call a workflow designed — count it

Run this against the drawn diagram (Stage 3) and again against the written MDL (Stage 5). Every
line ends on a number, and the number has a denominator taken from the workflow itself. Write the
counts down; "checked" with no count is the unfalsifiable-checklist failure this list exists to
prevent.

| # | Check | Bound |
|---|---|---|
| 1 | Paths that end exactly once (§1) | N of N paths; 0 activities after a terminal |
| 2 | Boundary events whose type is named **and** whose terminator matches that type (§2) | N of N boundary events |
| 3 | Parallel splits with ≥ 2 paths, and 0 *End workflow* / 0 *Jump to* at **any** depth inside a branch (§4) | N of N splits |
| 4 | Enum-branching activities carrying every value **plus** Empty (§5) | N of N decisions + call-microflows-returning-enum + AI agent tasks |
| 5 | User tasks whose targeting mechanism is named, with the sentence it came from quoted (§6) | N of N user tasks — `ASSUMED: no targeting` is a legal entry, blank is not |
| 6 | User tasks that either have an error handler for empty targeting, or a targeting expression that provably cannot be empty (§6) | N of N user tasks |
| 7 | Multi-user tasks with decision method **and** completion timing stated, sourced to a business rule (§7) | N of N multi-user tasks |
| 8 | Expressions referencing only `$WorkflowContext` / `$WorkflowInstance` (§8) | N of N expressions |
| 9 | Event sub-processes with exactly one start event, correct family, and recurrence within bounds (§3) | N of N sub-processes |
| 10 | Constructs checked against §11 and marked *proven* or *hand-add in Studio Pro* | N of N constructs used; every hand-add is a build-plan checklist row |
| 12 | Called microflows carrying `EXPOSED AS WORKFLOW ACTION` — the workflow editor's toolbox, so a human hand-adding a row-10 construct can find them (`learned-workflow-patterns.md` §26) | N of N called microflows that are **not** `SUB_` prefixed; get N from `mxcli callers <Module.MF>`, which reports the workflow at depth 1 |
| 11 | **If the source is a BPMN/swimlane diagram:** pools counted, lanes carried into row 5's targeting, and every element screened against §13 | N pools = N workflows; N of N source elements screened; every NOT-SUPPORTED element has a `fit-gap.md` row. *"Source is not a process diagram"* is a legal entry |

A workflow going into a build plan with row 10 unfilled is the omission this file exists to stop:
the model builds, `mx check` is green, and a construct the requirements asked for is simply not
there.

---

## 13. Reading a BPMN source — pools, lanes, and the elements Mendix cannot express

**Read this whenever the source of a process is a BPMN diagram, a Visio/drawio process map, or any
"swimlane" picture** — which is most migrations of a real approval or case process. §11 answers
*what can mxcli write*; this section answers the question before it, *what can the engine express
at all*, and it is the one an unsupported source element fails at.

Mendix publishes its own element-by-element verdict:
[BPMN coverage](https://docs.mendix.com/refguide/bpmn-coverage/). Read the live page rather than
trusting the table below to stay current — this is a summary as of 2026-09-14, and the platform
moves. **Two hops, never one:** BPMN element → Mendix construct (this section) → MDL writability
(§11). A native element that mxcli cannot script is a hand-add, not a gap; a BPMN element Mendix
does not support is a *redesign*, and it belongs in `fit-gap.md` at Stage 3, not in a build log at
Stage 5.

### Pools and lanes are implementation, not decoration

This is the mapping most often lost, because a swimlane picture reads as documentation:

- **One pool = one workflow.** The workflow *is* the process boundary. A source diagram with
  three pools is **three workflows** with messages between them, not one workflow with three
  regions. Count the pools before you count anything else — a three-pool source collapsed into a
  single workflow is a different application, and no gate downstream will notice.
- **A lane = a targeting statement.** Mendix implements lanes as user-task assignment via roles
  and workflow groups, so every lane boundary a task sits inside is a claim about *who works it*.
  Carry the lane name into §6's targeting derivation as the requirement sentence, then choose the
  mechanism by §6's rules — and heed §6's warning: a lane labelled with a role name is **not**
  evidence that a role XPath is the right mechanism, because a lane often names a *population*
  whose members are data on the record.
- **Cross-pool arrows are `CALL WORKFLOW` or `NOTIFY WORKFLOW`**, never a transition. A message
  flow that crosses a pool boundary in the source is an integration point in the build plan.

`architecture-blueprint.md` Step 3d draws cross-persona journeys as a *documentation* artifact.
That is a different thing from this, and does not discharge it: a journey diagram shows handoffs
between people, this decides how many workflows exist and who each task targets.

### The mapping table

| BPMN element | Mendix | Then check §11 for |
|---|---|---|
| Exclusive gateway (XOR) | **Native** — Decision | **BUG-76.** Qualified outcome spelling, `exec --no-check`; a Boolean `true`/`false` decision is clean on v0.24.0 (§11). Often better expressed as outcomes on the preceding user task — §15 |
| Parallel gateway (AND) | **Native** — Parallel Split | **BUG-121.** Path terminators after every write — `learned-workflow-patterns.md` §18, §23 |
| **Inclusive gateway (OR)** | **Workaround** — parallel split *with a decision on each path* | Both damaged constructs at once. **Cost this explicitly in `fit-gap.md`**; do not let it enter a build plan as one row |
| User task | **Native** — User Task | proven. Page takes `System.WorkflowUserTask`; targeting microflow takes two parameters |
| Multi-instance parallel user task | **Native** — Multi-User Task | proven; decision method + completion timing are a hand-add (§7) |
| Service / script / business-rule / manual task | **Native or workaround** — Call Microflow | proven; quote the `WITH` value |
| Send task | **Workaround** — Call Microflow + Notify Workflow | proven |
| Receive task | **Native** — Wait for Notification | proven; v0.26.0 takes a name, and NOTIFY needs `TARGET` |
| Call activity / reusable subprocess | **Native** — Call Workflow | proven |
| Event sub-process | **Native** | **hand-add** — no MDL construct, in any position (§3, §11) |
| Timer: intermediate catch, boundary interrupting/non-interrupting | **Native** | non-interrupting proven; interrupting proven on v0.24.0, **a hand-add on older binaries** (§2, §11) |
| Message / signal / conditional / escalation / compensation / cancel events | **Workaround** — microflow combinations | per-case; §11 has no row, so probe before promising |
| Link events (throw/catch) | **Native** | unprobed in MDL |
| None start / none end | **Native** | end-of-branch is **not expressible** — §4, §11 |
| Text annotation | **Native** | **not writable** — `MDL-WF04`, mxcli#1007 |
| Data object / input / output / store | **Workaround** — domain entity + workflow parameter | the context entity, §2 of `learned-workflow-patterns.md` |
| **Event-based gateway** | **NOT SUPPORTED** | redesign |
| **Complex gateway** | **NOT SUPPORTED** | redesign |
| **Embedded / transaction / ad-hoc subprocess** | **NOT SUPPORTED** | redesign |
| **Terminate end event** | **NOT SUPPORTED** | redesign — and note this is the platform's own statement of the same hole §4 and §11 describe from the MDL side |
| **Multiple / multiple-parallel events** (all variants) | **NOT SUPPORTED** | redesign |
| **Group artifact** | **NOT SUPPORTED** | drop; it carries no behaviour |

### What to do with an unsupported element

Never silently drop it and never approximate it in the build. Each one is a `fit-gap.md` row at
Stage 3 naming the source element, why Mendix cannot express it, and the redesign chosen — and if
the redesign changes what the business process *does*, that is a `PROJECT.md` decision to confirm
with a human, not an architecture call (`interview-protocol.md`).

Two that reliably cost more than they look:

- **Event-based gateway** ("whichever happens first: a reply, or the timer") has no construct.
  The usual redesign is a user task with a non-interrupting boundary timer, which changes the
  semantics — both branches can run. Say so out loud.
- **Terminate end event** ("stop the whole instance from here") is unsupported platform-side *and*
  inexpressible in MDL. Model global cancellation as an interrupting event sub-process (§3) —
  which is itself a Studio Pro hand-add. One source element, two hand-adds, and a redesign.
