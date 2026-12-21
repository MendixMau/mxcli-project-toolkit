# Skill: ui-loop — look at the page you just built, before you build the next one

**Applies to:** any project building pages or snippets.
**Runs:** after every page-building script (`Pipeline mode: balanced`: one viewport, 1280, plus 390 on a module's first page row; 390 + 1280 at module close, `module-review.md`), and any time someone says the UI looks wrong.
**Cost:** minutes. That is the point — it is cheap enough to run ten times per module.

---

## What this is, and what it is NOT

This is the **cheap, repeatable look during the build**. One page, one screenshot, four questions,
no report. Run it, fix what it finds, keep building.

**It does NOT discharge `Gate: UI`** (`iterative-build-loop.md` step 14), and it does not replace
`module-review.md` stage 4. Those are the *one* review a module gets before it is called done —
every page in the module derived from the model, a written verdict each, a stated denominator, an
HTML report with the screenshots embedded. That pass still runs, unchanged, at module close.

> **Read this before deciding the two are redundant.** `ui-review-loop.md` was tombstoned in this
> toolkit precisely because a second UI skill competed with the module-close review *for the same
> job at the same moment*, and the one that got skipped was always the looking. This skill is not
> that: it is a different **cadence**, not a second verdict. It finds defects while they are one
> script old; the module-close pass is still what decides whether the module is done. If you ever
> find yourself running this *instead of* stage 4, you have re-created the bug the tombstone
> records — stop and run the real pass.

---

## Why cadence is the whole point

`Gate: UI` fires **per module**. On a single-module app that is once, at the very end, after every
page already exists.

A stacked layout survived four scripts, every journey green, until module close looked
(2026-08-24; `process/baseline-incident-history.md` § UI5).

The gate was not missing. Its cadence was too coarse to catch anything early.

---

## The loop

After a script that creates or changes a page:

1. **Run it and open the page** — through real navigation, as a real user role, not a direct URL.
   An app that opens already signed in (no login form) is not that role: `login()` fails it.
2. **Screenshot it, then open the PNG** (the Read tool). Take the viewport (`fullPage: false`,
   1280×800), not the whole page: a tall full-page shot reaches you shrunk to ~1024 px high
   with unreadable text. Below the fold, scroll and take a second viewport shot.
   Name the file after the page —
   `order-overview.png` or `Order_Overview_1280.png` for `Orders.Order_Overview`. `bin/exec.sh`
   recorded the page as owed a look when the script landed; opening a screenshot whose name
   contains the page name, taken after that build, is what clears it. Until every built page is
   cleared, `gate-check.sh <project> 5` FAILs and names the pages still owed (`page-fidelity.js`
   does not clear it: a text score is not a look). Two unattended builds shipped every page
   unseen before this existed. A page that genuinely needs no look: `--waive look/<Module>
   --reason "..."`.
   Opening a journey run's own screenshot of the page clears it too: `bin/look-ledger.sh shots`
   lists every owed page as OPEN (that journey step's PNG, open it) or UNREACHED (no journey got
   there: a short gap-fill journey, or `page-audit.js`), so OPEN pages need no separate pass.
   **A hand-written screenshot script that logs in must end with `helpers.logout(page)`**: a
   closed browser keeps its session, and six leaked ones hit a trial licence's cap, so every
   later journey fails login as "Sign in failed" (speed experiment E2).
3. **Ask four questions** against the page's wireframe (or the design system if there is no
   wireframe):
   - **What's missing?** A field, button, column or whole section that should be there and isn't.
   - **What looks wrong or unfinished?** Broken or stacked layout, unstyled elements, sections
     jammed together, duplicated headings, placeholder text, no page title.
   - **Would you put this in front of the customer tomorrow?** If not, one sentence why.
   - **Reachable?** Click to the page through the built navigation as that role. A `/p/` deep
     link that works while the menu does not is a defect the screenshot cannot show.
4. **Score it when a wireframe exists** — `node project-bin/page-fidelity.js` for the page. The
   row it appends to `docs/PAGE-FIDELITY.tsv` is the score of record (target ≥80%) and the
   `fidelity` obligation reads it; a page nobody scored is a page nobody checked, however the
   screenshot looked. The number prints as `text-match`: identifier overlap, blind to placement,
   nesting, size and colour. **It never replaces step 3** — a field build that ran it 38 times
   and never opened a screenshot shipped pages whose text matched and whose layout did not.
   `UNMEASURED` (exit 3) means there was nothing to compare — fix the input, it is not a score;
   `STUB IN MODEL` (exit 4) means a `Stub:` page is being scored as the build. No wireframe: waive it explicitly (`--waive fidelity/<Module> --reason
   "no wireframe"`) — there is no automatic discharge, and a module the obligation never hears
   about stays PENDING forever.
5. **Fix it now, or write it down now.** A defect that survives into the next script costs more to
   find and more to place.

**Judge from the screenshot, never from the CSS.** A page can have a perfect stylesheet and render
wrong — that is the exact escape this loop exists to close (`module-review.md`, the pixel rule).

---

## The screenshot harness is an instrument too

"Judge from the screenshot" only holds while the screenshot is true. Two harness defects,
both found in one afternoon on a field build (2026-09-22), produced screenshots that
were about to be written up as app defects:

**1. One width per run, set at context creation. Never `setViewportSize` on a loaded page.**
The harness loaded each page at 1280, shot it, then resized the same page to 390 and shot it
again. Atlas's off-canvas sidebar region (`mx-scrollcontainer-left region-sidebar
mx-scrollcontainer-toggleable`) does not re-collapse on resize, so **all seven** 390px shots
came back with the navigation drawer open over a dimmed page. Re-shot from a browser context
*created* at 390, the same pages render a collapsed hamburger and full-width content. An
entire earlier review round carried a "drawer covers content" verdict from this artefact, on
both widths, in both directions — the 1280 shots were called broken when they were fine.

```js
// wrong: one context, resized between shots
await page.setViewportSize({ width: 390, height: 844 });
// right: one context per width, page loaded inside it
const ctx = await browser.newContext({ viewport: { width, height } });
```

**2. A control that is 0×0 at one width may have a reachable twin outside the container you
scoped to.** At 390 the overview grid is Atlas `hide-phone`: `.mx-name-btnOpenDetail`
measures 0×0, and the control a user actually taps is `.mx-name-btnOpenDetailNarrow` in the
phone list view — which lives **outside** the `.mx-name-dgMyRequests` container. A selector
scoped to the grid passes at 1280 and times out silently at 390. Target the visible one of
both, not the container: `page.locator('.mx-name-btnOpenDetailNarrow:visible,
.mx-name-btnOpenDetail:visible').first()`.

**The rule that falls out of both:** before writing up a responsive finding, ask which side of
the camera it is on. The tell is *uniformity* — a defect on 7 of 7 screens at exactly one
width is the harness until proven otherwise; a real layout defect is usually on one or two
screens. Confirm by re-shooting one screen from a fresh context at that width before the
verdict is written. Journey harnesses have the same failure mode as the instruments in
"Related" below: they are code, they are read as ground truth, and nobody scores them
(`tool-output-is-not-ground-truth.md`).

A screenshot artefact is never a finding about Mendix (`process/baseline-incident-history.md` § UI8).

---

## The prompt

Hand this to an agent, or run it yourself:

```
Run the app and open <page>, logged in as a real user role. Screenshot it.

Compare what you see against its wireframe in design/wireframes/ (or against
design/ds.css if there's no wireframe) and tell me:
  - What's missing — a field, button, column or section that should be there and isn't.
  - What looks wrong or unfinished — broken or stacked layout, unstyled elements,
    sections jammed together, duplicated headings, placeholder text, no page title.
  - Would you put this page in front of a customer tomorrow? If not, one sentence why.

Judge from the screenshot, not from the CSS. Don't fix anything yet, just give me the list.
```

Deliberately unprimed: no list of known bugs to hunt for. Tell someone to look for two specific
things and they find those two and stop, and whatever else is wrong with *this* app goes unseen.

---

## What the loop costs — measured

Greenfield pilot, cloud container, mxcli v0.20.0 `run --local --watch` kept warm, 2026-09-04,
one page script (`create or replace page`, one class changed):

| Step | Time |
|---|---|
| `bin/exec.sh` (doctor-quick + check + snapshot + exec + mxbuild gate) | 44 s |
| watch rebuild + hot-apply (runs *inside* the 44 s — it reacts to the write, not the gate) | 18 s, overlapped |
| journey to the page + screenshot, warm browser | 3 s |
| **edit → screenshot in hand** | **~47 s** |

So the look costs under a minute per page script, and the watch surfaced a real error
(CE6083, a design property the theme does not support) in its own log **before** exec.sh's
gate reported it — two independent readings of the same build. What the look then showed:
the "fix" (`Class: 'form-vertical'`) landed in the model, passed the gate, and changed
nothing on screen, because the theme, not the page, decides the form orientation — the
first row of the table below, met on the first attempt.

**Keep the app current without rebuilding it.** Same measure on an existing app (field run
2026-10-07, cloud container, one page change), from exec to the change on screen:

| How the app picks up the change | Time |
|---|---|
| `mxcli run --local --watch` kept running (page change) | ~18 s |
| same, security or navigation change (it restarts itself) | ~60 s |
| `bin/test-stack-up.sh` → `docker reload --skip-check` | 93 s |
| restart (`docker run --wait`) | 179 s |

So keep `run --local --watch` running beside the session; `test-stack-up.sh` notices a stale
Docker app and reloads it, but that path is five times slower. `docker reload --css` does not
compile SCSS: a `main.scss` edit needs the build.

`test-stack-up.sh` recognises the watch loop as this project's app: `mxcli run --local` (v0.24+)
writes `.mxcli/run-local.json` beside the `.mpr` while it serves, and a live pid there plus a
Mendix answer on its port publishes `APP_OWNERSHIP=verified`, `APP_SOURCE=run-local`, so the e2e
config tests it without `ALLOW_UNVERIFIED_APP=1`. It never reloads or restarts that loop. Started
without `--watch`, a model edited since boot is reported stale with the restart to run.

## What watch picks up — and what it does not

**Trigger:** `bin/exec.sh` printed `→ Watch: restart needed`, or the running app shows something
that looks like a defect right after an exec. The timings above make watch look like a complete
live loop. It is not. In a 20-task UX-fix run over three apps (mxcli v0.26.0, Mendix 11.15,
2026-10-12) watch silently missed the right-hand column below: about 26 restarts, and several
diagnosis rounds spent on "defects" that were a stale runtime (#284, #275, #285).

| Watch applies it (~4 s reload) | Watch does NOT apply it — restart the app |
|---|---|
| `ALTER PAGE` / `ALTER SNIPPET` edits to an existing page: widgets, captions, classes, visibility | a microflow created, dropped, or dropped and recreated — the old body keeps serving (**v0.26 era; mxcli v0.33.1 hot-applies it, see "Hot fix loop"**) |
| a new or changed snippet | a new attribute (stored or calculated), a new entity |
| `create or replace page` of a page that already exists | a GRANT / REVOKE, a new module role or user role |
| | a new page (`create page`), or a page that gets a `Url` — the route table predates it and the deep link lands on Home |
| | theme SCSS or theme JS (`themesource/`, `theme/`) — one edit dropped the page bundles (404), another left a 24 px column the model says is 120 |

`bin/exec.sh` runs this table after every applied script (`--watch-compat <script>` alone
writes nothing): it reads statement heads, checks theme SCSS/JS against the app's boot time, and
prints `restart needed: <reasons>`, `watch can apply this`, or, for a statement in neither
column, `unknown — restart if behaviour looks stale`. Advisory only — it never blocks. A `create or replace page` is reported reloadable
with a note: restart if that page is new, because a script cannot tell new from replaced.

**A stale runtime looks like a defect.** Before diagnosing any of these right after an exec,
restart the app and re-run once:
- a security error opening a page you just granted;
- `NoClassDefFoundError` for a widget or Java class;
- a picker or data-source error on a widget that was just rebound;
- a deep link that lands on Home (the route table predates the new `Url`);
- 404s on `dist/...` or `deployment/web/pages/...` after an SCSS or page edit;
- a microflow that still behaves as before your change;
- the watch log shows `build failed: ... IO_PathNotFound ... deployment/web/pages/<Module>.<Page>.js`
  (#285): an SCSS or page edit landed while the previous incremental web build was still running,
  and the bundler read page bundles that build had just removed. 74 of these in one night, in two
  of three apps; one took the runtime down mid-suite, the rest left stale or 404ing pages. The
  failed build does not recover by itself: **restart** (about 40 s). If it happened during a
  journey sweep, rerun only the journeys that failed after it — they are infrastructure faults,
  not product failures. Pacing edits so one watch build finishes before the next write lands
  makes it rarer.

**Restart only your own app: `./bin/app-restart.sh`.** It stops only the process that
`mxcli run --local` recorded for this project (`.mxcli/run-local.json` beside the `.mpr`), with
that process's own children, never anything found by name or pattern. It starts the app again
with the same command line, and returns once the port serves `index.html` and the JS bundle
it loads answers 2xx (exit 0); on failure it names the part that is down. `--probe` checks
without restarting. It refuses, and stops nothing (exit 3), when there
is no record, when the record belongs to another project (a copied project carries the
original's), or when it cannot recover the start command. On Windows, pass `--cmd '<how you
started it>'` once; it is remembered after that. `--dry-run` says what it would do. A Docker-hosted
app uses `bin/test-stack-up.sh --restart` instead. This is the one restart an implementer may run
without the lead (`dispatching.md`).

**Under `mxcli run --local`, restarts matched every "it signs me out" report** in one field app,
and the trial licence's own 2–4 h stop is a restart too. Before a long suite run `bin/licence-budget.py` and restart first when the batch will not fit. If a human may be using the app, say so
in chat **before** restarting. When a human reports "it keeps signing me out", compare the runtime
log's `successfully started` lines with the times first: 7 starts in ~90 min of theme work lined up
with the reports (#337). That is a **timing match**; no session table was inspected, and sessions
do persist in `System.Session` across a container restart (`measured-claims.md`), so the
mechanism is open.

## Hot fix loop — LOOK rounds and post-release fixes

**Trigger:** a LOOK or review round has produced a list of page or microflow fixes, or a post-release
fix round is about to start. Do not run exec, rebuild, restart, boot and retest per fix: one
watched app serves the whole round.

1. Once per round, `./mxcli run --local --watch --detach --db-type hsqldb -p <app>.mpr` (own ports if
   another app runs; `./mxcli run status -p <app>.mpr` says whether one already does).
2. Per fix: `./bin/exec.sh <fix>.mdl`, nothing else. exec.sh keeps every guard and its gate runs on a
   copy while the watcher is paused, so the two do not fight (probed). When the watcher is a detached
   run, its last line `→ Watch:` is the watcher's own verdict from `mxcli run wait`, not the table's guess:
   `build #N via reload in Ns` = it is live, screenshot it now; `the watcher already restarted the
   runtime` = a domain change, it is live, sign in again, **do not also run `app-restart.sh`**;
   `could NOT apply this` = read the CE it prints, the app still serves the old model.
3. Re-look at the page you changed, as before (ledger, one LOOK per page). Only a domain change
   (entity, attribute, association) restarts, and the watcher does that itself.

**Measured** (mxcli v0.33.1, small app, 2026-12-21; edit to applied, watcher alone / through exec.sh):
page edit 5-9 s / 29 s first run, 13-16 s warm; microflow create, drop, drop-and-recreate 3-5 s /
13-18 s, and `mxcli test --attach` saw the NEW body; entity added 31-38 s (watcher restarts itself).
One microflow fix cycle: 62 s (exec 18 s, then the `app-restart.sh` the old table prescribed, 44 s)
before, 33 s after. The gate, not the app, is now the floor.

**Not proven on a hot-patched runtime.** The hot app is for iterating only. Before the module's
final LOOK, the final-look pass and the journeys: `./bin/app-restart.sh` (a fresh boot of the model on
disk; `module-close.sh` already builds in full), then look and journey against that. New page with a
`Url`, grants, roles and theme SCSS/JS stay on the restart column above: the watcher reported a
reload for a new routed page in the probe, but no browser confirmed the deep link.

## When it finds something — which side is actually wrong

The symptom is easy to see. **Where the fix goes is not, and the instinct is usually wrong.**

| Symptom | Check first | Where the fix goes |
|---|---|---|
| Page renders unstyled / stacked / ignoring its layout | Does the class the page references actually exist in `themesource/<module>/web/main.scss`? | Usually the **theme**, not the page. A wireframe's own inline `<style>` can hold real page-specific layout CSS that `ds.css` does not — if nobody ported the rule, the page is correct and the theme is missing it. Add the rule. See `learned-stylegallery.md` § "Don't Stop at ds.css". |
| A popup shows its title twice | Does the body restate the popup's own `Title:` as an H1? | The **page**. The popup chrome already renders a title bar; delete the in-body heading. See `learned-page-patterns.md` § "Popup Pages — Never Duplicate the Chrome Title". |
| Sections flush together, no page title, off-scale gaps | The spacing scale and page scaffold | The **page**. `design-spacing.md` §2–3. |
| Referenced class exists nowhere at all | — | Either: invent the rule, or the class name is a typo. Decide which; do not delete a class that the wireframe genuinely specifies. |

**Warning on `design-audit.js`:** its `rung6/wireframe-chrome` finding cannot yet tell genuinely
wireframe-only annotation markup apart from real page layout CSS that was never ported. Its wording
reads as *"delete this class"*; for row 1 above the correct fix is the opposite. Check which case
you have before acting on it.

---

## Related

- `iterative-build-loop.md` step 14 — `Gate: UI`, the per-module gate this loop feeds. Still
  mandatory; this does not discharge it.
- `module-review.md` stage 4 (LOOK) — the full pass: every page in the module, 9-row rubric,
  stated denominator, HTML report. The verdict of record.
- `ui-preflight-pages.md` — read *before* building a page; this skill is the check *after*.
- `design-spacing.md` — the spacing scale and page scaffold this loop judges against.
- `ui-review-loop.md` — tombstone. Read it before proposing to merge this file into
  `module-review.md`; it explains what merging cost last time, and why cadence is the difference.
- **Mechanical instruments that run alongside the eyeball look, added 2026-08-25/26 from a
  second field run** (a `rem`-vs-10px-root defect family this loop's own "look at it" step
  cannot see by eye — a 1.6× size error reads as merely "a bit small," not as broken):
  - `project-bin/check-design-portability.sh` — greps `ds.css`/theme for units and selectors
    that cannot match what Mendix emits (`rem` against the real root, `table`/`th`/`td`
    selectors, positional `nth-child` rows). Run before porting, and at the Stage-3 gate.
  - `project-bin/check-page-shell.sh` — a binary gate on the page shell (column, layout/nav,
    one H1) against the wireframe, before `exec`.
  - `project-bin/page-fidelity.js` — the scored companion: headings/actions/content/classes
    against the wireframe, weighted. Run it after drafting and again after `exec`. Every run
    is appended to the project's `docs/PAGE-FIDELITY.tsv` — the first **non-stub** row per
    page is the first-build score of record against the ≥80% target; later rows are the
    rework curve. Forward-reference stubs are scored with `--stub` (row marked `stub`,
    exempt from the target — declared at scoring time, never claimed afterwards).
    A page with no row was never scored, and that absence is itself a finding.
  - `learned-stylegallery.md` § "The Mendix DOM contract" and § "Every class states its
    carrier" — the same class can render correctly on one widget and half-apply on another
    (Atlas's compound selectors on `ACTIONBUTTON` beat a single design-system class); state
    the intended carrier in the component table, don't assume it.
  None of these replace the look — a portability check cannot tell you a heading is missing,
  and this loop cannot tell you a `rem` is 62.5% of what was authored. Run both.
