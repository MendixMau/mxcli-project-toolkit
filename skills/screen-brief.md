# Screen Brief — Decide What Each Screen Is For Before Drawing It
**Applies to:** migration | requirements-driven
**Purpose:** Turn thin use cases into a written brief per screen, so the wireframe is drawn from decisions, not improvised.
**When:** after `design-artifacts.md` Steps 2 and 2b, before the first wireframe (Step 3).

**The failure this stops.** The use case says "system displays all records". The wireframe gets a table of
`Item 1 / Item 2`, three blue buttons, no filter and no empty state. Nothing said who opens the
screen, to do what, over how many records.

## a. Gap scan — ask before you assume

Per use case, list what is open: who does it and how often; the task or decision it serves; what comes
next; which fields decide it; record counts now and in two years; what may go wrong; who may only view.

Put **at most 5** to the user, the ones that change a screen most, per `interview-protocol.md`: in
chat, each with a recommended answer (`user-only` facts such as real data volumes carry none and are
asked on their own). The rest are rows in `analysis/sme-questions.md`, where `bin/open-questions.sh`
collects them for the Stage 3 gate; a question noted only in the brief never gets there. Never guess silently.
Those asked in chat get a row too. `Stage 3` keeps a row there.

```
| ID | Question | Recommended | Status | Stage |
|----|----------|-------------|--------|-------|
| SB-1 | May an owner withdraw an approved request? | yes, until arrival | Unraised | Stage 3 |
```

Set `Status` to `Raised` once asked, `Answered: <answer>` once decided. The brief cites the id: `open: SB-1`.

## b. Object × action × role matrix

List the objects the users talk about (not the database tables), every action on each, and who does it:

| Object | Action | Role | Use case | Screen |
|---|---|---|---|---|
| Berth request | approve / decline | Harbourmaster | UC-04 | Request_Review |
| Berth request | withdraw | Boat owner | — | Request_Detail |

Derive screens from the rows: a place to find each object, a place to see it, and a place for each
action that fits neither. Then write both lists:

- **Use cases without a screen** (each use-case id missing from the Use case column).
- **Screens without a use case** (each inventory screen no row reaches). Add the requirement or cut it
  (`design-artifacts.md` Step 3b); mark login and the like `chrome`.

A screen added or dropped here is updated in the Step 2 inventory and the Step 2b per-page table.

## c. One brief per screen

```
### <Screen> — <role>
Job:            one sentence, one verb
Primary action: <one button label> | none — read-only
Page type:      <row from the table below>
Contents:       fields / columns that serve the job, in order of importance
States:         empty / loading / error-validation / no permission — each "drawn" or "n/a: reason"
Volume:         <n now, n later> -> search / filter / sort / paging, or "none, under one screen"
Sample data:    3–5 realistic rows, including the awkward one (longest name, missing value, overdue)
open:           <sme-questions id, e.g. SB-1, if any>
```

**One job, one primary action.** Of two candidates, one is secondary or belongs on another screen;
equally strong buttons leave the user guessing ([GOV.UK button](https://design-system.service.gov.uk/components/button/),
[Carbon button](https://carbondesignsystem.com/components/button/usage/)).

### Page type

Layout is a Bootstrap-grid / Atlas *kind*, not a template name: pick the project's page template of
that kind ([grid](https://getbootstrap.com/docs/5.3/layout/grid/)).

| Page type | Use when | Don't use when | Layout kind | Basis |
|---|---|---|---|---|
| List with filter | the job is to find items in a set too long to scan | a handful of items; show a plain list | full-width: title, filter bar or column filters, data grid | [MoJ filter a list](https://design-patterns.service.justice.gov.uk/patterns/filter-a-list/), [Carbon filtering](https://carbondesignsystem.com/patterns/filtering/) |
| Detail | one object is read, then acted on | rows of like records (that is a table) | heading with status, key-value blocks, related lists below | [GOV.UK summary list](https://design-system.service.gov.uk/components/summary-list/) |
| Form | one object is created or edited in one sitting | a long or reference-heavy form in a popup | one column, grouped sections; popup only if short and self-contained | [Carbon forms](https://carbondesignsystem.com/patterns/forms-pattern/), [Carbon dialog](https://carbondesignsystem.com/patterns/dialog-pattern/) |
| Multi-step | three or more steps in a fixed order | fewer steps, any order, or a step count that changes with answers | step indicator, one section per step, review before submit | [Carbon progress indicator](https://carbondesignsystem.com/components/progress-indicator/usage/), [GOV.UK check answers](https://design-system.service.gov.uk/patterns/check-answers/) |
| Inbox / approval | a role works through items waiting for them | people browse all records (list with filter) | queue grid, oldest or most urgent first; row opens a review page with its object | **our rule** |
| Dashboard | a role checks a few figures and decides where to go | the job is one queue or one object | top row of few key figures, most important first; each leads to its list (our rule) | [Carbon dashboards](https://carbondesignsystem.com/data-visualization/dashboards/) |
| Master-detail | people step through items and compare without leaving the list | the detail needs full width, or the screen is narrow | two columns: list left, selected item right; stacks on narrow screens | **our rule** |
| Confirmation | a submission ends and the user must know what happens next | a routine save by staff; return to the list with a message | centred block: what was done, reference, next step, one link onward | [GOV.UK confirmation pages](https://design-system.service.gov.uk/patterns/confirmation-pages/) |

**Inbox / approval is our own rule:** no pattern page cited here covers a work queue. A row shows what
picks the next item (who, what, age, due); the review page puts the evidence beside the decision; approve
is primary, reject secondary and asks for a reason; then return to the queue; say what happens when
someone else decided first.

GOV.UK writes for public, occasional users: keep the clarity, not one-question-per-page on staff screens.

### States

| State | Rule | Source |
|---|---|---|
| Empty | say why it is empty and what to do next; "nothing yet", "no match for this filter" and "not allowed" are different messages | [Carbon empty states](https://carbondesignsystem.com/patterns/empty-states-pattern/) |
| Loading | placeholder shapes for content on first load; a loading indicator for an action the user started | [Carbon loading](https://carbondesignsystem.com/patterns/loading-pattern/) |
| Error / validation | keep what was typed; say what is wrong and how to fix it, at the top and beside the field | [GOV.UK validation](https://design-system.service.gov.uk/patterns/validation/) |
| No permission | view-only shows readable values without the action; no access says so and how to get it | [Carbon read-only](https://carbondesignsystem.com/patterns/read-only-states-pattern/), [Carbon empty states](https://carbondesignsystem.com/patterns/empty-states-pattern/) |

Volume decides the furniture: paging only when there is more than one page
([GOV.UK pagination](https://design-system.service.gov.uk/components/pagination/)), and filters and sorting
apply to the whole set, not the visible page.

A `SUPPLIED` or `FAITHFUL` screen is briefed from its design or screenshot, which wins on layout; a
missing state is a question, not a redesign. A reused wireframe's brief may read `as <Screen>, except: …`.

## d. Where it lives, and when it is done

Write `design/screen-briefs.md`: matrix, trace lists, briefs. Not inside `design/interaction-model.md`,
whose tables and headings the Stage 3 check reads.

**Draw each state** in the wireframe as `<div class="wf-state" data-state="empty">` (or `loading`,
`error`, `no-permission`). Like other `wf-` blocks it shows only with **Show bindings** and is not scored
by `page-fidelity.js`. A control inside it still needs `data-bind` or `data-cut`.

**Done when:** "**N of N screens briefed, M of M use cases traced**" heads the file, N = Screen Inventory
rows, M = BRD use cases; a use case with no screen needs a written reason. Each brief marks all four
states. "12 of 14 briefed" is not done.

## Bad vs good (a fictional marina)

**Bad:**
> Requests — displays all berth requests. Buttons: Add, Approve, Export.

**Good:**
```
### Request_Inbox — Harbourmaster
Job:            decide the next waiting berth request
Primary action: none — read-only (a row opens Request_Review)
Page type:      inbox / approval
Contents:       arrival date, boat name, length (m), owner, waiting days
States:         empty drawn ("No requests waiting") / loading drawn / error n/a: no input / no permission n/a: menu hidden for other roles
Volume:         ~15 waiting, 40 in summer -> sort by arrival date, paging at 20, no search
Sample data:    "Grey Heron, 9.4 m, arrives tomorrow, waiting 6 days";
                "Tern, 6.1 m, arrives 14 May, waiting 1 day, no insurance date";
                "Northern Light of the Outer Skerries, 17.8 m, arrival date passed, waiting 21 days"
```
