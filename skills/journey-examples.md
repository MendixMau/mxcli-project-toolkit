# Journey examples — a guided tour of the contract

**Companion to `journey-proof.md`.** That skill argues *why* a journey is asserted at five rungs and
why each rung needs a mutant. This one is the worked reference for the file you actually have to
write: what every field does, what reads it, and what happens when you leave it out.

**Preconditions are a different skill.** What the seeds need to find, who is allowed to create it,
and how the fixture gets reset between a real run and a control run: `fixture-seeding.md`.

**Where the journey list itself comes from:** when the project ran Stage 3, the blueprint's
cross-persona journey table (`architecture-blueprint.md` Step 3d) is the seed — one journey file
per row.

## The files

| File | What it shows |
|---|---|
| `examples/journeys/minimal.journey.json` | The smallest thing the runner will still walk: login, land, one text assertion. Two rungs, and it says so. |
| `examples/journeys/full.journey.json` | Every field the runner reads, and the only one of the three that supports all seven control mutants. **Copy this one.** |
| `examples/journeys/no-seed.journey.json` | A screen fed from a mock/REST source: empty `seeds[]` with a `_seedNote` explaining why there is nothing to seed, and rungs 4–5 named as absent instead of faked. |
| `examples/brd/F101-booking-requests.brd.json` | A trimmed BRD so the requirement pointers in the journeys actually resolve. |
| `examples/validate-journeys.js` | Static contract checks with no app, no browser, no database. `--selftest` proves each rule can fail. |

The domain is invented (booking requests and an equipment catalogue). Nothing in it corresponds to
any real project.

```bash
node examples/validate-journeys.js --selftest                                  # 19 rules, each watched going red
node examples/validate-journeys.js --brd examples/brd examples/journeys/*.json # the examples themselves
node examples/validate-journeys.js --brd <brdDir> journeys/*.journey.json      # your project
```

---

## Read this before the field table

**Everything below was read out of `tests/e2e/journey-runner.js`.** Where the runner does not
consume a field, it is documented as *not read* rather than described from the spec — because a
field that appears in a real journey and is ignored by the engine is a finding, not an example.

Three of those are worth knowing before you write anything:

1. **`persona` is a label, not a credential.** The runner prints it and copies it into the walk. It
   authenticates with `cfg.user` / `cfg.pass` (env `TEST_USER` / `TEST_PASS`) and can fall back to
   `cfg.fallbackUser`. Nothing reconciles the two. A journey whose `persona` says `approver_test_user`
   while `TEST_USER` is unset walks as whatever `config.js` defaults to, and the report names the
   persona anyway. On a fallback the runner records `login INVALID` and **skips every journey** — the
   findings file then contains one row and no walk at all.
2. **Any key you invent is ignored.** All the `_why` / `_note` / `_seedNote` / `_dataRungGap` keys in
   the real journeys and in these examples are author commentary; the runner never reads them. That
   is what makes JSON journeys tolerably self-documenting. The exception is a comment object dropped
   *inside* an array the runner iterates (`textPresent`, `ordered`, `checks`) — there it becomes an
   assertion.
3. **The `rung` field in the findings is not a number.** It is one of `ui`, `trace`, `data`,
   `outcome`, `control`. The runner's own header comment numbers the rungs differently from
   `journey-proof.md` (see *Spec vs. runner* at the end). Do not build tooling on the numbers.

---

## Field reference

### Journey level

| Field | Required? | What reads it | If omitted | Worked value |
|---|---|---|---|---|
| `id` | no | walk record, control-mutant ids, screenshot filenames, finding name | warns, uses file basename; duplicates refused | `"J-PR-01"` |
| `title` | no | printed; copied into the walk | blank title in the report | `"Booking request — pick an equipment item, submit for approval"` |
| `persona` | no | **printed and copied into the walk only** — never used to log in | the walk shows `cfg.user` instead | `"approver_test_user"` |
| `requirement[]` | no, but see below | fallback pointer list for every step that declares none; also attached to the seed-failure and outcome findings | findings carry an empty requirement — "23 pass" becomes a claim about the app, not the spec | `["F101#/useCases/0/mainFlow/0"]` |
| `seeds[]` | no | resolved in array order before the walk | nothing to substitute; the walk still runs | see below |
| `steps[]` | **yes** | the walk | nothing happens | see below |
| `outcome` | no | rung 5, after the last step | rung 5 is absent, which `journey-proof.md` classes as `fault` — say why in a `_outcomeGap` note | see below |
| `requiresEnv[]` | no | suite preflight, before the browser opens | not checked. An unset mock credential then shows up as INVALID rungs mid-walk | `["MOCK_API_KEY"]` → one `SETUP  env:` line for the suite, and the journey is not walked |
| `requires[]` | no | suite ordering and the precondition gate (walk runs, not `--positive-control`) | file order, no gate | `["request-at-review"]` runs after the journey that `leaves` it. If that journey did not complete: `precondition not met: request-at-review (left by journey J-SUBMIT, …)` |
| `leaves[]` | no | ordering. The token holds only after a **clean** walk (no FAIL/INVALID) | — | `["request-at-review"]` |
| `consumes[]` | no | ordering (every `requires` holder of the token runs first). The token is gone after this journey | — | `["request-at-review"]` on the journey that approves the request and moves it on |
| `resetsData` | no | printed at suite start; `--protect-state` refuses the journey | not flagged — a run can wipe a rehearsed or hand-seeded state unannounced | `true` on a journey that resets or reloads demo data |
| `assertLanding` | no | after login, before any click: fails on any visible outline or focused box-shadow (`--assert-landing` does the same for the whole run) | no landing check | `true` on a journey that proves a focus or "selected" style |
| `device` | no | before the browser opens: a Playwright device profile (user agent, touch, scale) at the profile's `screen` size, or `{ "name", "viewport": { "width", "height" } }` to set the size | the default 1440x900 desktop window — Mendix then serves the Responsive profile, so a phone journey fails at step 1 for a setup reason | `"iPhone 13"` → 390x844, phone user agent, touch |
| `viewport` | no | as `device`: `{ "width", "height" }` is a desktop window of that size; add `"isMobile": true` for a phone (iPhone 13 user agent) | as above | `{ "width": 390, "height": 844, "isMobile": true }` |
| `geolocation` | no | from step 1 on, until a step sets its own (see `steps[]`) | no position — a nanoflow reading it gets "permission denied" | `{ "latitude": 52.37, "longitude": 4.90, "accuracy": 10 }` |

**One run is one device.** One run is one browser context and one sign-in, so a run whose journeys
need different devices exits 2 before the browser opens, with one `SETUP  device:` line naming which
journeys need which; run each group separately. `JOURNEY_DEVICE=<name>` (or `desktop`) applies one
device to every journey in the run. An unknown name is refused with the nearest known ones; the
runner never swaps in a neighbouring profile. After launch it measures the viewport, user agent and
touch points on `about:blank` and exits 2 on a mismatch, before any sign-in. The device is written to
the findings file and to each walk. Position: Chromium allows geolocation only on a secure origin, and
`http://localhost` counts as one; an app on another plain-http host gets no position.

The three state fields are free strings that you choose. A `requires` token that no journey in the
run `leaves` is left to the fixture (the runner lists it once and does not gate it). Journeys with
none of the fields run exactly as before.

### `seeds[]`

```json
{ "name": "equipmentName",
  "sql": "SELECT Name AS n FROM Booking.Equipment WHERE EquipmentCode = '{{equipmentCode}}' LIMIT 1" }
```

| Field | Required? | Behaviour |
|---|---|---|
| `name` | yes | becomes `{{name}}` |
| `sql` | yes | run through `helpers.oqlScalar` — **the first SELECT alias of the first row** (never the alphabetically-first key mxcli prints). Every column must be aliased (`AS n`); mxcli rejects an unaliased `SELECT`. |

- Seeds resolve **in array order** and may reference **earlier** seeds. That is the whole reason
  `equipmentName` is keyed off `equipmentCode` rather than being a second `LIMIT 1`: two unordered
  `LIMIT 1` queries can return different rows, and then the journey selects equipment A and asserts
  about equipment B.
- A seed returning `null` or `""` **aborts the journey** with a single `INVALID` finding. Not `FAIL`.
  `fixture-seeding.md` lists four causes of that with four different owners — never report it as one.
- There is **no way to generate a run-unique value**. Seeds read the database; they do not mint. This
  is why the data rung's queries are whole-table (below).
- Substitution happens in: `actions[].value`, `actions[].match`, `ui.textPresent[]`,
  `ui.textAbsent[]`, `data.oql[].sql`, `data.assocMustBeSet[].mustPointAt.value`, `outcome.sql`, and
  later seeds' `sql`. **Not** in `ui.ready`, `ui.checks[]`, `spans.*`, `data.creates`, or
  `assocMustBeSet.assoc` / `.target` / `.entity`.

### `steps[]`

| Field | Required? | What reads it | If omitted |
|---|---|---|---|
| `name` | in practice, yes | prefixes every finding this step records, and names it in the walk | every finding reads `undefined: …` |
| `requirement[]` | no | **replaces** the journey list for this step's findings | inherits the journey list |
| `actions[]` | no | performed in order before any rung | the step asserts about wherever the walk already is (legitimate for a first landing step) |
| `ui` | no | rungs 1–2 | no landing guard: later rungs may measure the previous page |
| `spans` | no | rung 3 | no trace assertion |
| `data` | no | rung 4 | no data assertion. `null` is fine and is what the read-only real journeys use |
| `geolocation` | no | before this step's actions: grants the browser's position permission once, then sets the fix. It holds until the next fix; permission and position are cleared between journeys. `{{seed}}` placeholders allowed | the previous fix, if any |

A `geolocation` value that is an unresolved placeholder, not a number, or out of range records
`setup … geolocation INVALID` and stops the journey; it is never sent as 0,0. `_geolocation` (files
written before the field existed) is read when `geolocation` is absent, with a WARN — rename it: the
validator treats `_` keys as comments and does not check them. An unknown step key close to one of
these names (`spams`, `geolocaton`) is reported by `validate-journeys.js` as a likely typo.

If a step's actions throw, or its landing guard fails, the runner records the failure and **returns
from the whole journey** — later steps and the outcome rung produce no rows at all. A missing outcome
row means "the walk did not get there", never "not applicable".

### `actions[]`

| `do` | Fields read | Notes |
|---|---|---|
| `nav` | `group`, `item` | Anchor `title` attributes, clicked as a user would. Nav groups toggle — journeys must start from a reset state. **See `testing-shape.md` §4a rule 4 for the canonical statement of this trap.** |
| `click` | `widget`, `row`?, `in`? | Waits for attached, scrolls into view, requires visible, then `click({force:true})`. Not visible → throws → step `FAIL`. A grid repeats one widget name per row, and the bare name clicks whichever row rendered first: `row` (substituted) picks the one innermost row (`tr`, `[role=row]`, list/template-grid item) that shows it as whole words (`Order 1` never matches `Order 10`), `in` scopes to one container widget by bare name. No row says it, or two rows do (`ambiguous`) → throws → step `FAIL`. |
| `fill` | `widget`, `value`, `row`?, `in`? | Targets `input`/`textarea` inside the widget. `value` is substituted. `row` / `in` scope it exactly as for `click`; without them the first match on the page gets the text, so a repeated textbox in a list view or grid is filled in row 1. |
| `combobox` | `widget`, `match` | The heavy one — see below. |
| `dismissModal` | — | Clicks up to three modal-footer buttons. |
| `wait` | `ms` | **`ms`, not `settleMs`.** |
| `back` | `timeout` (default 15000) | Browser Back: Mendix rebuilds the previous page from its own history and re-sends the client state, a path no in-app click takes. Back that leaves the app (login page, another origin) throws → step `FAIL`. |
| `offline` / `online` | — | `context.setOffline(true / false)`: the browser leaves or rejoins the network; the page is not touched and nothing settles. A journey still offline at its end is put back online, and if it walked every step it gets `setup … back online at the end INVALID` (add the `online` step). The sign-out always goes online first. A legacy `wait` whose `label` names `context.setOffline(true\|false)` is honoured, with a WARN asking for the verb. |
| anything else | — | throws `unknown action` → step `FAIL`. |

Every action also reads `settleMs` (a fixed wait *after* the action; when absent the runner waits until the page is idle — no progress bar, DOM still — via `tests/e2e/settle.js`, and `SETTLE_MODE=fixed` restores the old 1200) and `label`
(**display only** — the walk narrates `Click "Submit for approval"` while keeping `.mx-name-btnSubmit`
for whoever has to fix it). `widget` is a bare Mendix widget name; the runner prepends `.mx-name-`.

**`combobox` asserts as it goes**, and this is the most instructive code in the runner. It reads the
option list, refuses to proceed if nothing matches `match` (rather than falling back to option 0),
steps the highlight while re-reading `aria-activedescendant` each time, then re-reads the committed
input value and requires it to contain `match`. It emits its own `PASS` row for that. The reason is
recorded in the source: a fallback-to-index-0 once committed a real, valid, *neighbouring* row, and
every downstream rung agreed with it — the row saved, both FKs were non-null, the span was `OK`, and
the screenshot looked perfect.

### `ui` — rungs 1 and 2

| Field | Vocabulary | Behaviour |
|---|---|---|
| `ready` | **full CSS selector** | Rung 1. `page.locator(ready)`, 12s. Fail → `FAIL` + a `NOT-REACHED` screenshot, and every rung below is recorded `INVALID`. |
| `checks[]` | **bare widget names** | Visibility of `.mx-name-<name>`, 4s each. `FAIL`, not `INVALID`. |
| `textPresent[]` | strings, substituted | Substring of `body.innerText`, case-sensitive. |
| `textAbsent[]` | strings, substituted | Present → `FAIL` with `"the screen contradicts the data"`. |
| `textPresentIn` / `textAbsentIn` | `{ "<bare widget name>": [strings] }`, substituted | One row per string, `in <widget>, page says "…"` / `does NOT say`: the same substring test over that widget's `innerText` only (`.mx-name-<widget>`, first match), re-read for up to 4 s until it holds. A widget that is not on the page is `FAIL` for both keys. The form a state change needs; see below. |
| `no5xx` | `true` (opt-in) | One more row, `no HTTP 5xx during the step`: any answer ≥ 500 from the first action to the landing guard is `FAIL`. Mendix can draw a page's frame while every data source on it failed (560 on `/xas/`), and `ready` alone then reads `PASS`. |
| `pseudoText[]` | strings, substituted | One row per string, `CSS content says "…"`: `PASS` when a rendered element's `::before` / `::after` content contains it. For sentences authored in CSS (an empty-state message as `content:`), which `innerText`, and so `textPresent`, never sees: a correct page FAILs `textPresent` there. Elements that are not rendered (`display:none`) are skipped. No control mutant yet. |

**A page-wide `textPresent` is not an outcome check for a state change** (#864). After Approve, a
page that never refreshed still shows the row in the source list, and that stale row carries the
same text, so `textPresent` passes; a page-wide `textAbsent` fails the *correct* page, where the row
now shows in the target list. Assert both halves, scoped, on the step that clicks, before any
navigation (a reload would hide the missing refresh):

```json
{ "name": "Approve the report",
  "actions": [{ "do": "click", "widget": "btnApprove", "in": "listNew", "row": "{{tag}}" }],
  "ui": { "ready": ".mx-name-listBoard",
          "textAbsentIn":  { "listNew":   ["{{tag}}"] },
          "textPresentIn": { "listBoard": ["{{tag}}"] } } }
```

The bad version, green on a stale page: `"ui": { "textPresent": ["{{tag}}"] }`. A success message
(what lint rule MXTK-UX003 asks for) is not the outcome either: assert the row moved. A journey whose
only text claims are `textPresentIn` gets its `ui-text` control mutant through the first such widget.

`ready` and `checks` take **different vocabularies**, and mixing them up is the easiest mistake in
the format: `checks: [".mx-name-btnGo"]` becomes `.mx-name-.mx-name-btnGo`, which reports as a
missing button rather than as a broken contract.

The success screenshot's timing follows `testing-shape.md` §4a rule 7 (canonical): after actions
and landing guard, before text/trace/data.

### `spans` — rung 3

```json
"spans": { "ordered": ["Booking.ACT_Request_Save", "Booking.ACT_Request_Submit"],
           "mustNotFire": ["ACT_Request_Delete"] }
```

| Field | Behaviour |
|---|---|
| `ordered[]` | Matched **exactly** against the `mx.microflow.name` tag, so **module-qualified**. Subsequence check over span start time: incidental flows between them are tolerated, a reorder or a skip is not. Spans sharing a start time are treated as concurrent. |
| `mustNotFire[]` | Compiled with `new RegExp(n)` against the same tag, so an unqualified name works as a substring. |
| `liveness` | Optional, read **only for a negative-only claim** (`mustNotFire` with no `ordered`). It names a microflow (`mx.microflow.name`) or a span operation that the step is known to produce, such as the page's data-source retrieve. |

**A negative-only claim is judged only when tracing is shown to be live (#150).** A step whose whole
proof is "X did not run" declares `mustNotFire` alone. Cancel on a reset confirmation is one such step:

```json
"spans": { "mustNotFire": ["ACT_Settings_ResetAll"], "liveness": "Settings.DS_Settings_Get" }
```

The step can rightly capture zero spans, and so does Jaeger down. So the runner waits the full
capture window and then needs one piece of evidence that tracing was live:
- the `liveness` span was captured; or, with no `liveness` declared,
- any span from the service since this journey began (a 2 s clock-skew margin; the previous journey's spans do not count).

With no evidence the step is `INVALID`, never a pass. If the step's capture is non-empty and no
`liveness` is declared, those spans count as the evidence. Declare `liveness` whenever the step has
a span it always produces; it is the stronger reference.

**A `spans` block that declares neither `ordered` nor `mustNotFire` is `INVALID`.** The array
shape `[{ "mf": …, "status": … }]` is one example. The runner no longer skips it, and
`validate-journeys.js` reports it.

Declaring `ordered` buys `assertNoErrors` for free, and that is the check worth having: it walks
**activity** spans, so it sees a caught error that leaves the microflow span `OK` while the work did
not happen. Zero spans captured is `INVALID`, never a pass — `[].every()` is `true`.

### `data` — rung 4, which is three claims

| Field | Behaviour |
|---|---|
| `creates` | Entity name. Row count is baselined **once, before the walk**, for every distinct `creates` in the journey; after each check the baseline advances to the observed count. |
| `delta` | Expected change. **Defaults to 1** when `creates` is set — declare `0` explicitly if the step must write nothing. |
| `assocMustBeSet[]` | `{entity?, assoc, target, mustPointAt?}`. `entity` defaults to `data.creates`. |
| `mustPointAt` | `{attr, value}` — `value` is substituted. |
| `oql[]` | `{label, sql, expect \| atLeast}`. |

```
delta           the row was created              → "something was saved"
assocMustBeSet  the FK is non-null               → "…WITH its association"
mustPointAt     the FK points at the seeded value → "…at the RIGHT one"
```

`assocMustBeSet` is measured as an **assocGap**: `COUNT(*)` minus `COUNT(*)` over an `INNER JOIN`,
because the join silently drops null-FK rows, so the difference is exactly the rows that saved
without their link.

**Set-ness is not correctness, and the scope caveat is bigger than the spec implies.** Both queries
run over the **whole table**, not over the row this run created:

- `assocMustBeSet` goes red forever if one legacy row has a null FK, whatever this run did.
- `mustPointAt` passes if **any** row anywhere points at the seed — including one an earlier run
  wrote. It is only a per-run claim on a fixture that is reset between runs.

Since seeds cannot mint a run-unique value, there is no way to scope these to "my row" inside the
contract. Reset the fixture, or state the weakening in the report. `fixture-seeding.md` §"One more
contract" is where the reset belongs; note that `--positive-control` writes real rows too.

An `oql` entry (or an `outcome`) with **neither `expect` nor `atLeast`** is recorded `INVALID`, not
`PASS` — the runner refuses to print a green cell for a check that cannot go red. Prefer `atLeast`
when the fixture carries history: "at least one linked row now exists" is honest where "exactly one"
is a lie about the data.

### `outcome` — rung 5

`{sql, expect | atLeast}`, substituted, run once after the last step. Per-step deltas can each be
right while the net result is wrong: a request that saved, linked correctly, and never left `Draft`
passes every rung above and fails here. The runner reads `outcome.sql` specifically — a journey that
spells it `query` gets no rung 5 and no complaint.

---

## Rerunning in a fix loop

Inside a fix loop, rerun only what failed: `--rerun-failed` reads the last findings file for this
mode (`journey-findings.json`, or the control slot under `--positive-control`; `--rerun-failed=<file>`
names another) and walks every journey with a non-PASS row. `--only=<id,...>` names them instead. Either
way the runner adds every journey that `leaves` a token a chosen one `requires`, transitively, so the
declared state is rebuilt. It prints `PARTIAL RUN … N of M journeys` and writes
`journey-findings-rerun.json`, so the full run's findings are never replaced. A partial run is not a
result: run the whole suite at module done, build complete and before deploy. An aborted or missing
findings file exits 2 ("run the journeys in full first"); an unknown `--only` id exits 2 naming it.

## Running journeys in parallel

`--parallel` (or `--parallel=N`, a ceiling) runs journeys that cannot disturb each other as tabs of the
one signed-in context, against one running app; the rest follow serially. Use it when a full run is slow
and most journeys only read, or write different entities. Without the flag nothing changes. N comes from
`parallel-budget.js` (cores, RAM, load, trial seat budget: tabs share one seat); any doubt prints
`parallel: N=1 (reason)` and runs serially. One run is still one persona.

**Lane rules** (`journey-lanes.js`), on any doubt apart:

- A shared `requires` / `leaves` / `consumes` token keeps the declared order (two `requires` may overlap).
- Journeys writing the same entity, or writing what another reads in SQL, never overlap. Writes come from
  `data.creates`, `data.assocMustBeSet` and the optional `"writes": ["Module.Entity"]`. Add `writes` for
  anything else a journey changes (an approve button changes a row no `data` block names).
- A journey that clicks or types and names no write target never overlaps a writer or a journey that
  reads. A read-only one says so with `"writes": []`.
- A journey that asserts screen content never overlaps a writer until it says what it reads:
  `"reads": ["Module.Entity"]` (`[]` = nothing another journey could change). SQL checks do not stand in
  for it: the screen may show more than they query.
- Give trace (`spans`) and `resetsData` journeys a `writes` declaration too, or every later journey that
  reads or writes follows them into the serial tail and the speed-up is lost.

**Serial tail**, after the waves: `resetsData`; `"countsTotals": true` (it asserts a total on screen or in
OQL); any `spans` claim (a trace window holds every tab's microflows); offline/online and geolocation
(context-wide); and any later journey that conflicts with a tail journey. A suite made of trace claims
gains nothing. A `resetsData` journey moves after journeys that followed it without depending on it:
give those that need the fresh data a `requires` token it `leaves`.

Findings add `wave` and `lane` per row and a `parallel` block with each wave's wall-clock. A tab that
meets `Maximum number of sessions exceeded` is INVALID and says so: rerun serially. A FAIL seen only under
`--parallel` is checked with a serial `--only` run before it counts as a finding; if serial passes, a
`writes`, `reads` or `countsTotals` declaration is missing. A tab that loses the shared session (a
journey signed out) is INVALID too.

## Same data for every run: --restore-data

Leftovers from the last run change what the next one measures. Seed once, then
`./bin/data-snapshot.sh snapshot`; `journey-runner.js --restore-data` (serial or `--parallel`) restores it
before the sign-in and writes `dataRestore: {restored, seconds}` to the findings. Without the flag
nothing changes. No snapshot, a failed restore, or `--protect-state` on the same run: exit 2, nothing
walked. It restarts a `run --local` app (PostgreSQL or HSQLDB, localhost only; it must be running on
the port under test) and **overwrites the
local data**, including anything added by hand since the snapshot. Retake the snapshot after a model
change that reshapes data. Studio Pro and Docker apps are not supported.
"out of shared memory" on a large PostgreSQL schema (hundreds of tables; nothing changed): raise
`max_locks_per_transaction` in `postgresql.conf` and restart PostgreSQL.

## Requirement pointers

Format: `<BRD id>#<RFC 6901 JSON Pointer>`, e.g. `F101#/useCases/0/mainFlow/6`, resolving into
`F101-*.brd.json`. `examples/brd/F101-booking-requests.brd.json` is a trimmed BRD in the real
schema so that every pointer in the examples resolves; `validate-journeys.js --brd <dir>` checks them.

**The runner does not resolve them.** It copies the string into every finding it records and never
looks at it. Nothing in the harness will tell you a pointer is dangling — which matters, because a
dangling pointer looks in the report exactly like a satisfied one.

Two conventions the real journeys got right and are worth copying:

- **Point at what the check actually exercises**, not at the module. A nav step points at
  `#/useCases/0/mainFlow/0` and `#/security/rolesToPages/0`; a submit step points at the flow line
  and the page action.
- **Do not attach a pointer a walk cannot cover.** One real journey deliberately leaves a
  site-scoping requirement off every step and records in a note that no check can catch it, because
  it is a static property of the model and the page renders identically either way. An attached
  pointer is a claim of coverage.

If a journey has no BRD at all, say so in a `_requirementGap` note and leave `requirement` empty.
Inventing a pointer to fill the cell is the exact failure the harness exists to prevent.

---

## Common mistakes

Each of these is either an error path in the runner or a correction recorded in a real journey.

| Mistake | How it presents | Fix |
|---|---|---|
| `checks` given a selector, or `ready` given a bare widget name | a missing-button `FAIL` that sends you to the page instead of the contract | `ready` = selector, `checks` = bare names |
| `mustNotFire` with no `ordered`, on an app whose tracing is down | `INVALID — negative-only claim … with no liveness evidence` | fix Jaeger/OTel, or declare `spans.liveness` with a span the step always produces |
| `spans` block with neither `ordered` nor `mustNotFire` | `INVALID — spans block declares neither …` | declare the claim, or remove the block |
| Unqualified name in `ordered` | `FAIL` on a microflow that did run | qualify it; `ordered` is an exact match on `mx.microflow.name` |
| `ready` guessing where a commit lands | one real journey expected the commit to return to the home page; it stays put and updates in place. The guard failed loudly and marked the rest `INVALID` | that is the guard working — fix the contract, not the app |
| `oql` / `outcome` with no `expect` or `atLeast` | `INVALID` on every run, forever | declare a bar; prefer `atLeast` on a fixture with history |
| Two independent `LIMIT 1` seeds | the journey selects one row and asserts about another | key the second seed off the first |
| Unaliased seed SQL | seed resolves to `null` → whole journey `INVALID` | `SELECT Name AS n …` |
| `wait` with `settleMs` | the wait is `settleMs` after a 1000ms `wait`, not what you wrote | `wait` reads `ms` |
| A `_note` object inside `textPresent` / `ordered` / `checks` | the comment becomes an assertion | comment on the parent object, never inside an iterated array |
| Treating "seeds returned nothing" as a feature failure | someone debugs the app for a fixture gap | `INVALID`; see `fixture-seeding.md`'s four-cause table |
| `persona` drifting from `TEST_USER` | the report names an identity that never walked | keep them in step; check `usedFallback` in the findings file |
| Reading a green `assocMustBeSet` as "linked to the right row" | the wrong-but-valid neighbour passes everything | add `mustPointAt`, and reset the fixture so it means something |
| Running `--positive-control` against a demo baseline | the control run writes real rows | separate fixture; the runner already writes controls to `journey-findings-control.json` |

---

## What each example proves under `--positive-control`

`journey-proof.md` requires all **seven** mutants, and a rung with no mutant is `fault`, never `pass`.
Mutants that a journey cannot support are skipped silently, so a "green control run" over the wrong
journey proves less than it looks like:

| Journey | Mutants it can produce |
|---|---|
| `full` | all seven — `ui-landing`, `ui-text`, `trace-order`, `trace-negative`, `data-delta`, `data-target`, `outcome` |
| `no-seed` | four — the two UI and the two trace mutants |
| `minimal` | two — `ui-landing`, `ui-text` |

Report the count, not the colour.

---

## Spec vs. runner — divergences found while writing this

Stated so a reader is not surprised, and so whoever owns the spec can decide which side to change.

1. **`persona` implies authentication in the spec's pipeline table; the runner never uses it.**
2. **Rung numbering does not agree.** `journey-proof.md` numbers landing/text/spans/data/outcome 1–5;
   the runner's header says "four rungs" and its inline comments label spans as rung 2, data as 3 and
   outcome as 4. The emitted `rung` field is a string enum (`ui`/`trace`/`data`/`outcome`/`control`).
3. ~~**`mustNotFire` is gated on `ordered`.**~~ Resolved (#150): a negative-only claim is evaluated
   against a liveness reference (see `spans` above).
4. **Rung 4's queries are whole-table**, so `mustPointAt` is a weaker claim than "the row this run
   created points at the seed" unless the fixture is reset.
5. **A journey that bails early emits no outcome row at all** — silence, where the spec's discipline
   would ask for `fault`.
6. **The pointer example `F007#/rules/3` in `journey-proof.md` does not resolve** against the real BRD
   schema, which has no `rules` key. Point at `useCases` / `pages` / `security` / `microflows`.
7. **"A step with zero checks is `fault`" is not enforced by the runner** — such a step simply records
   nothing. Whether the normalizer catches it was not verified here.

## Honesty note

The three example journeys **have never been executed.** There is no app behind
`Booking.BookingRequest`. They are validated statically — they parse, and they pass all 16 rules
in `validate-journeys.js` (19 since #150), whose own `--selftest` shows each of those rules going red on a
deliberately broken input. Everything stated about runner behaviour was read out of
`tests/e2e/journey-runner.js`, `helpers.js` and `otel.js`; anything that could not be settled by
reading is marked *not verified* rather than guessed.
