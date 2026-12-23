# Design Artifacts — Design System & Wireframes Before Pages
**Applies to:** migration or requirements-driven build (works from documents/SME input — no legacy source needed).
**Purpose:** Produce the UI/brand layer of the architecture phase — a versioned design system, then wireframes for every screen — so page-building has a visual spec to hit and the eventual Atlas theme is generated, not hand-tweaked screen by screen.
**Upstream:** `migration-pipeline.md` Phase 6 (`.mx-brd.json`), source screenshots, BRD `pages`/`useCases`
**Downstream:** `iterative-build-loop.md` (its Step 11 screenshot-coverage check verifies built pages against the wireframes produced here); `learned-stylegallery.md` (turns the design system into a live Mendix StyleGallery module); `ui-preflight-pages.md` (mdl-agent cross-references these artifacts before every page build)
**Companion:** `architecture-blueprint.md` (the structural half of the same phase — run in parallel); `dataviz` skill (for any chart/KPI colors)

---

## When to Use This Skill

- You have module boundaries and need the *look* nailed down before building pages.
- Someone asked for "a design system," "wireframes," "the brand," or "a clickable prototype."
- You're about to build pages and have no visual reference to check them against.

---

## Why This Step Exists

A wireframe with no visual language is half a spec, and page-by-page styling produces drift. Two things must exist before the first page:
1. **A design system** — tokens (color/type/spacing/radius/shadow/motion) + components — that maps to Atlas variables, so the app *inherits* the brand.
2. **Wireframes** — one per screen, annotated with source-field → Mendix-widget mappings — so the build loop has something concrete to verify coverage against.

Get these right and the build loop's job becomes mechanical: reproduce the wireframe with real bindings.

---

## Step 0a: Capture Brand Research (before touching any CSS)

Before writing a single token, produce two markdown files that record the research and decisions
that will drive the design system. These are versioned project artifacts, not scratch notes.

**`design/brand.md`** — brand decisions document. Include:
- Palette table: each brand color with its hex, its role name (`--brand-primary`, etc.), and a
  one-line "use for" note
- Typography: chosen typeface(s) and web-safe fallback; rationale if different from client default
- Deliberate inversions: if the client's corporate brand uses color X as primary but the app uses
  it as CTA (and something else as primary), record this explicitly — e.g. "KT corporate uses red
  as primary; this app inverts: primary = black, CTA = red (one per page rule)." Undocumented
  inversions confuse every future maintainer.
- Atlas variable mapping table: `--primary → $brand-primary`, `--surface → $background-color`, etc.
  This is the bridge from your token decisions to `theme/web/custom-variables.scss`.
- **On mxcli ≥ v0.20.0, also emit the tokens as an `--mxt-*` block** (in the design-system CSS or a
  dedicated `design/mxt-tokens.css`): `mxcli theme create <name> --from <that-file> -p app.mpr`
  scaffolds a project-owned theme directly from `--mxt-*` declarations — light palette from bare
  declarations, dark palette from ones inside a `prefers-color-scheme: dark` / `.theme-dark` /
  `[data-theme="dark"]` block — replacing the hand-edit of `custom-variables.scss` entirely.
  The contract is strict and helpful: a `--mxt-*` name the base theme does not declare is
  **refused, not silently written** (nothing would read it), and `mxcli theme show <base>` prints
  the exact vocabulary to target. Tokens the design does not name keep the base theme's value, so
  a three-colour brand still yields a complete theme. Keep the Atlas mapping table for pre-v0.20
  projects and for tokens outside the `--mxt-*` vocabulary.

**`design/target-ui.md`** — UX pattern inventory from the client mockup or source app. For each
pattern found in the source (filter bar, detail form, barcode scan flow, status badge, etc.),
note: pattern name / Atlas implication (which widget type, which layout approach) / any constraint.
This bridges "what the client UI does" to "what actually needs to be built in Mendix" before
wireframing starts.

---

## Step 0b: Establish the Branding Basis ✋ (a real interview, not a footnote)

Branding is an input, not an afterthought — and not a checkbox to tick silently. Run the full interview protocol (`conversion-runbook.md` §1): propose the options below with evidence for which fits this project, state the assumption if none is given, and get an explicit answer before designing. This is a `✋` gate — record the `CONFIRMED` choice in `PROJECT.md`, it cascades into every token below and doesn't get to default silently.

| Basis | When | Effort |
|---|---|---|
| **Client branding guidelines** (logo, palette, type, spacing) | Real project — request them as an analysis deliverable | depends |
| **Atlas defaults** | No brand, like-for-like rebuild — matches the actual build target 1:1 | zero |
| **Ideation-library direction** (ui-ux-pro-max, question D1 below) | No brand, demo / presales / POC — a deliberate, current look | low |
| **Neutral placeholder palette** (the `dataviz` reference palette) | Design-forward but brand-agnostic, swap later | low |

**Atlas defaults fit a like-for-like rebuild, not a demo.** When coverage comparison against the
source is the point, Atlas defaults are right: the wireframes look like what Mendix will render.
For a demo, presales or POC build, prefer a deliberate **showcase direction** instead — fidelity
covers behaviour, not looks. Measured on two runs of this pipeline over the same
source app (2026-10): the run that carried the source app's own look produced clean, generic,
dated wireframes; the run where the user demanded "more 2027, slick, modern" is the one they
picked side by side. Neither run used the ideation library below, which was then a passive
paragraph here. Record the choice; it cascades into every token below.

### Two questions, asked in order — never merged into one

1. **"Is there a brand guideline, a style guide or an existing design system?"** — `user-only`
   (`interview-protocol.md`): asked on its own, with **no recommendation**, never as a line in a
   batch. A yes ends here: the brand is the basis.
2. **If there is no brand: "Where does the look come from?"** — a `choice`, asked in the Step 0b
   batch next to the navigation-layout question below, in the two-options-plus-recommendation
   shape:

> **D1 — Design direction (no client brand)**
> There is no brand guideline, so the look is ours to choose. Purpose on record: *<quote the
> Stage P purpose row from `PROJECT.md`>*.
> - **(a) Three directions from the ui-ux-pro-max ideation library.** I fetch a public, MIT-licensed
>   design dataset (88 styles, 192 palettes, 74 font pairings, 119 UX rules) read-only, at a
>   pinned commit, into `.ideation/` (git-ignored, ~30 MB, ~2 s). I search it for this domain and
>   come back with three directions, safe to bold, as the next question. One more question; a
>   deliberate, current look.
> - **(b) Atlas defaults.** No fetch, zero effort, and the wireframes look exactly like what
>   Mendix renders, so coverage comparison is like-for-like. It also looks like every other
>   Mendix app.
>
> **I recommend (a)** for a demo, presales or POC build; **(b)** when the purpose is a faithful
> rebuild judged on coverage.

"Something else" is always open: a direction the user describes, or the neutral placeholder
palette. **Only a yes to (a) triggers the fetch. On (b) or anything else, nothing is fetched and
no network call is made.**

### On (a): fetch, search, propose three

The dataset is the fact source and its own search CLI is the instrument (Python 3 standard
library only, BM25 over the CSVs) — there is no toolkit wrapper. Fetch exactly the pinned commit,
from the project root:

```bash
PIN=09170eec67eefd46a7ae85de61b40c194020f997   # ui-ux-pro-max-skill master, 2026-09-27
git init -q .ideation/ui-ux-pro-max
git -C .ideation/ui-ux-pro-max fetch -q --depth 1 https://github.com/nextlevelbuilder/ui-ux-pro-max-skill "$PIN"
git -C .ideation/ui-ux-pro-max -c advice.detachedHead=false checkout -q FETCH_HEAD
grep -qxF '.ideation/' .gitignore 2>/dev/null || echo '.ideation/' >> .gitignore
cd .ideation/ui-ux-pro-max/src/ui-ux-pro-max/scripts
python3 search.py "<seed words>" --design-system -p "<App>" -f markdown   # one bundle per seed
python3 search.py "<words>" --domain ux -n 4                              # UX rules for the key screens
```

Moving the pin is a toolkit PR that changes this one line, never a per-project `git pull`.

Then the judgement, which is yours:

1. **Map the domain to rows yourself.** The dataset has no row for most enterprise back-office
   domains (purchasing, ERP, claims, case handling): a bare domain query returns noise (a
   purchasing query ranked "Food Delivery" second). Pick three seed queries that span safe to
   bold: the nearest product row (e.g. `invoice billing finance back-office enterprise`), the
   AI/agent row when the app has an agent (`AI agent copilot automation platform SaaS`), and a
   bolder option (`financial dashboard dark data-dense analytics`, or a bento/soft-UI style).
2. **Run `--design-system -f markdown` once per seed.** Each is ~3 KB (~800 tokens) and returns in
   under 0.3 s, so three directions cost ~2.5k tokens — cheap enough to run inside the interview.
   Keep the Style name, the Colors table, the Typography pair and the Avoid list. Drop the
   Pattern section (landing-page CTA advice such as "Contact Sales", wrong for a back-office
   app), the font `@import` URLs (the font goes into the theme) and the pre-delivery checklist
   (web/Tailwind items).
3. **Check every on-colour pair before you present it.** The palettes are mostly AA-adjusted
   already, but a dark row can make the primary vanish: `#0F172A` on `#020617` is 1.13:1, so that
   direction must use its accent as the action colour. Say so in the option, do not fix it
   silently.
4. **Present the three as the follow-up question** (D1a), each with a name, a one-line feel,
   five hex swatches, the font pair, one signature idea (what the agent or decision screen does
   differently), and the source rows. Recommend one, with the reason. If the user wants to see
   them, render quick HTML swatches — that is the CAC-4 brainstorm, not a design system yet.

**Reuse stops at the data.** The chosen direction lands as `ds.css` tokens (three tiers per
`learned-stylegallery.md`), the Atlas mapping table and StyleGallery choices — class-only CSS in
px. What never ports: `search.py --persist` (it writes `design-system/<app>/MASTER.md`, a second
design spec that would compete with `ds.css`); any CSS, Tailwind, React or `--stack` guidance;
the landing-page patterns; its chart colours (chart series come from the `dataviz` palette);
its spacing scale (the toolkit's is `design-spacing.md`, 8/16/24/32/48).

**Record it** as a Stage 3 row in the `PROJECT.md` Decisions table, with the commit and rows so
the direction can be reproduced:
`| 3 | Design direction: <name> — ui-ux-pro-max @ 09170ee; colors.csv "<Product Type>", styles.csv "<Style ID>", typography.csv "<pairing>" | CONFIRMED | user, <date>: "<their words>" |`
and repeat the source rows at the top of `design/brand.md`. On (b), record
`| 3 | Design direction: Atlas defaults (ideation library offered, declined) | CONFIRMED | … |`.

**Ask the navigation layout in the same interview.** Top-bar nav vs side-nav (and similar
high-level layout defaults) is a first-class design input, not a background rule: include it
as an explicit question in this gate's batch, with a recommendation and evidence like any
other option pair. If a build reaches wireframing and this question was never asked, that is
the gap to flag — a missing interview step — not a silent default to apply retroactively.
(Adopted 2026-08-31 after a project discovered its layout had been assumed both ways across
sessions.)

---

## Step 1: Build the Design System FIRST (two versioned files)

**Two files, not one:** a separate `design/ds.css` as the physical token/component source, plus
`design/design-system.html` as the annotated showcase that links it. This split is the
drift-prevention mechanism: every wireframe links `ds.css` via `<link rel="stylesheet"
href="../ds.css">` and never redeclares a token. Change a token in `ds.css` → every wireframe
and the showcase reflect it immediately. See `learned-stylegallery.md` for the full ds.css
architecture, three-tier token naming, and SCSS porting rules.

**Every check reads the stylesheet `design-system.html` links**, falling back to `design/ds.css`
(`project-bin/_design-css.sh`: Stage 3/5, `check-design-reaches-app.sh`, `design-audit.js`).
Keep that link pointing at a file that exists. Stage 3 names a non-default file in its verdict and
warns when nothing resolves. (#856: `design/_ds.css` passed Stage 3 while the obligation looked only
for `ds.css` and stayed owed all build.)

**`design/ds.css`** — the physical CSS file containing:
- `:root` CSS custom properties for all tokens (light theme) + `[data-theme="dark"]` overrides
- All component class blocks (`.kpi`, `.kt-badge`, `.stepper`, `.form-card`, etc.)

**`design/design-system.html`** — annotated showcase that `<link>`s `ds.css` and renders:

Contents of `ds.css` + what `design-system.html` renders:
- **Tokens as CSS custom properties:** brand ramp, accent, status (reserved), spacing, radius, type scale, shadow, motion — plus a full **light + dark** set. Dark mode is *selected* (its own steps), never an automatic flip. The selector depends on the theme machinery: on a project using **mxcli's theme system (≥ v0.20.0)**, the dark palette lives at `:root.theme-dark` (Atlas ships that class slot on `<html>`; mxcli's `--variant auto` follows `prefers-color-scheme` before first paint AND honours the class, and `theme switcher install` provides the user toggle) — declare dark *after* Mendix's own `_theme-dark.scss` or the app reverts to stock blue when the class lands. On a hand-themed Atlas project, use `[data-theme="dark"]` and avoid bare `prefers-color-scheme` — Atlas's own toggle conflicts with media-query-only dark mode. Either way the design system's *steps* stay selected, not auto-flipped.
- **Data colors** come from the `dataviz` skill's validated palette — do not hand-pick chart/KPI colors; run its validator if you swap any.
- **Components the app actually needs** (derive from the source screens, not a generic kit): buttons, inputs + validation, table/data grid with row actions, KPI/stat tiles, badges/status pills, dialog, toast, nav shell, plus any product-specific pieces.
- **An Atlas mapping table:** each token → its Atlas SCSS variable (`$brand-primary`, `$background-color`, `$font-color`, `$border-radius-*`, `$spacing-*`, `$font-family-base`, success/warning/danger). This table is what the build phase turns into `theme/web/custom-variables.scss` + design properties. **The SASS-variable table is Atlas 3 only.** On Atlas 4 (Atlas Core >=4), map tokens to CSS custom properties in `:root` with `$use-css-variables: true` first in `custom-variables.scss`; use `var(--x)`, not `$x`, and `color-mix()`, not `darken()`/`lighten()`; declare only the values you override.

**Render it and look at it** (headless-screenshot both light and dark) — the eye catches what code review misses. This is non-negotiable per the `dataviz` procedure.

---

## Step 2: Screen Inventory + the Input-Priority Ladder

List every UI surface (from BRD `pages`, the source, and the fit-gap's "Build (new)" rows). **"Screen count ≠ route count"** — walk dialogs/popups, not just top-level routes. Then pick each screen's design basis by this ladder:

```
1. Screenshot exists            → FAITHFUL wireframe (match it; it is ground truth)
2. No screenshot, BRD/use-case  → DESIGN FROM BRD (fields from page BRD, flow from use-case)
3. New / improved feature       → GENERATIVE (no source to match — design from scope + sibling screens)
```

For each screen also decide its Mendix surface: **top-level page** vs **popup page** vs **snippet**. Most source "dialogs" become popup pages or snippets off a main overview, not routes.

Record the inventory in `design/target-ui.md` under a `## Screen Inventory` heading, one markdown
table row per screen:

| Screen | Basis | Notes |
|---|---|---|
| OrderList | FAITHFUL | |
| OrderDetail | FAITHFUL | |
| OrderEditPopup | GENERATIVE | reuses OrderDetail's wireframe |

`design/wireframes/*.html` needs one file per row here — except a row whose Notes cell says the
screen **reuses**, is the **same as**, or **shares** another screen's wireframe; name which
screen it reuses so a reviewer can trace it. `bin/gate-check.sh`'s Stage-3 gate counts this
table against `design/wireframes/*.html` and reports `MANUAL <built> wireframes for
<inventoried> inventoried screens` when the build falls short of the inventory.

### Step 2a: Adopt a supplied design — map, do not redraw

**Trigger:** the corpus supplies clickable HTML prototypes or a design system (requirements-driven
or migration; a POC uses `poc-build.md` steps 1–4 instead). The prototype is the
target; Stage 3 maps it rather than drawing a second, drifting copy.

1. Screen Inventory rows (Step 2) get Basis `SUPPLIED` and the file in Notes.
2. Write `design/wireframes/PAGE-MAP.tsv`, one row per page: `<PageName><TAB><path>`. The path
   resolves against `design/wireframes/`, so a supplied file reads
   `Orders_List<TAB>../../prototypes/orders/list.html` (a route form, `…prototype.html#/<route>`,
   works too). `check-page-shell.sh`, `page-fidelity.js` (given the mapped file) and
   `ui-preflight-pages.md` Step 1 then treat the mapped prototype as the page's wireframe.
3. A supplied design-system stylesheet seeds Step 1 (`mxcli theme create <name> --from <css>`);
   do not invent tokens next to it.
4. Buildability pass as `poc-build.md` step 3: each interactive element BUILDABLE or
   REDESIGNED/DEVIATION, 0 unchecked; deviations go to the Stage 3 sign-off.
5. A screen with no supplied file is drawn per Step 3; a supplied screen with no requirement goes
   to Step 3b. Step 3d's LOOK runs over the supplied prototype.

**Done when:** "N of N inventoried screens mapped" (every page a row, every row's file on disk:
`check-page-shell.sh` reports a stale row), and the deviation list is in the sign-off. *Failure
(field run, 2026-11): prototypes supplied for every screen, none mapped; ~78 pages built against no
target, missing whole sections the prototypes show.*

---

## Step 2b: Interaction Model — before the first wireframe

With the Screen Inventory written and the role model CONFIRMED, write `design/interaction-model.md`
per `skills/interaction-model.md`: a home per role, an inbox per BRD user task, and one row per inventoried
screen naming how it is reached, its page parameter and its data view source. Do it before drawing:
wireframes drawn as one role looking at one record hide a page that shows "the first open record"
instead of the clicked one, and every later check compares the build with the wireframe.

---

## Step 2c: Screen Brief — before the first wireframe

Write `design/screen-briefs.md` per `skills/screen-brief.md`: ask what the use cases leave open (at most
5 questions), trace use cases to screens and actions, and brief every screen (one job, primary action,
page type, four states, data volume, sample data). **Done when** it reads "N of N screens briefed, M of M
use cases traced". *Failure: "system displays all records" drawn as `Item 1 / Item 2`, three equal
buttons, no empty state.*

---

## Step 3: Build Wireframes FROM the Design System

Each wireframe is assembled from Step 1's components — never restyled from scratch — and draws its Step 2c brief: its page type, primary action, states and sample data. One HTML per screen, or a single annotated showcase. Every wireframe opens with a **page contract** copied from its row in `design/interaction-model.md`:

```html
<div class="wf-contract">
  <p>Page parameter: Sales.Order</p>          <!-- Module.Entity, or: none — list page | none — singleton | none — home -->
  <p>Reached from: row of Order_Overview; row of Review_Inbox</p>
  <p>Drawn as role: Reviewer</p>
</div>
```

The value is the qualified entity (`Module.Entity`, a trailing `(note)` allowed) or `none — <reason>`,
in exactly that form (a later gate parses the line). `none` is a statement, not a blank: it says the page is a list, a
home or a singleton. The `wf-` prefix makes the block annotation, so `page-fidelity.js` does not score it as
page content and `assemble-prototype.js` hides it behind **Show bindings**. Draw the screen as the
role named there, with that role's menu.

**Base stylesheet.** Do not write your own wireframe CSS. Copy the toolkit's grey low-fi sheet once
(an existing copy is the project's: never overwrite it), then link it before the design system:

```
mkdir -p design/wireframes
[ -f design/wireframes/wireframe.css ] || cp <toolkit>/templates/design/wireframe.css design/wireframes/
```

```html
<link rel="stylesheet" href="wireframe.css">
<link rel="stylesheet" href="../ds.css">
```

Mark up with the classes Mendix renders, so each element maps to a widget: `btn btn-primary` /
`btn-default`, `card`, `form-group` > `control-label` + `form-control`, `table`, `badge`, `alert alert-*`,
`pagination`, `row` > `col-md-*`, and `region-topbar`, then `div.wf-shell` > `nav.region-sidebar` +
`main.region-content`.

**Wireframe checklist** — each drawn screen, before it is handed on:

- Page scaffold: one H1 in a header block (`design-spacing.md` §3).
- Spacing: gaps on the 8/16/24/32/48 scale; sections carry `spacing-outer-bottom-large` (`design-spacing.md` §2).
- One visually dominant primary action, and what the user came for is seen first (`module-review-look.md` rubric row 1; `module-review.md` stage 4).
- Each distinct content block is its own `card` (`ui-preflight-pages.md`, "Block separation").
- Forms show validation feedback; every write shows its response (`ui-preflight-pages.md`, "Validation feedback", "Response after a write").
- Project targets mobile: nothing overflows at 390 px (`must-haves.md` row 7).

**Home-screen options.** For each role's home screen only, draw a second layout,
`design/options/<Screen>.B.html` (linking `../wireframes/wireframe.css` and `../ds.css`): at most 1
extra file per role. The user picks A or B at the Stage 3 gate; record
`| 3 | Home layout, <role>: <A or B> — <why> | CONFIRMED | … |` in `PROJECT.md`, and a picked B
replaces the wireframe (fix its two links). A home screen drawn FAITHFUL from a screenshot (Step 2), or SUPPLIED
(Step 2a), gets no options.

Every wireframe also carries a **binding annotation** the build loop will check:

| Source field / element | Mendix widget | Datasource | Required | Read-only | Conditional |
|---|---|---|---|---|---|

This table *is* the build checklist `iterative-build-loop.md` Step 3 extracts. Getting widget type right here (combobox vs textbox, enum vs string) saves an `ALTER PAGE REPLACE` later.

### Screens link to each other, and assemble into one clickable prototype

The per-screen files stay the **source**: two agents can draw two screens in parallel without a
merge conflict, and every check (`check-page-shell.sh`, `page-fidelity.js`) reads one screen at a
time. What a stakeholder reviews is the **assembled output**, `design/prototype.html`: every
screen in one page, switched by hash route, so a flow can be clicked instead of read. A project
that hand-built such a page found the review markedly better than twenty separate files, and
twenty screens of static HTML is well under 1 MB, so there is no size reason not to.

Three conventions make a screen assemble:

1. **A route.** Put `data-route="order-list"` on the screen's `<body>`. Without it the route is
   the kebab-cased filename (`OrderList.html` becomes `order-list`). The screen named `index` or
   `home` is where the prototype opens; otherwise the first file by name.
2. **Real navigation.** Every link or button that goes to another screen is an
   `<a href="#/detail">` (or `href="OrderDetail.html"`, which the assembler rewrites to the
   route). A button that navigates nowhere is exactly the dead end Step 3b exists to catch, and a
   link makes it clickable, so draw it as one.
3. **A binding or a cut on every control.** Each `<button>`, `<a>` and `<input type="submit">`
   carries either `data-bind="<row>"` naming a row of that screen's `table.bind` (the row's `id`,
   its `data-row`, or the text of its first cell) or `data-cut="<reason>"` recording that it was
   removed from scope. A link whose `href` is a live `#/route` is bound by that href: its
   navigation target is the spec. Step 3b below is where the calls get made; this is where they
   get written down so a script can read them.

A screen that no BRD use case walks by design (login, a settings shell, an error page) carries
`data-chrome="<reason>"` on its `<body>`. The assembler keeps it on the section, and
`brd-validation.md` check 8 exempts it from route coverage.

Then assemble:

```
node project-bin/assemble-prototype.js            # reads design/wireframes/*.html + design/ds.css
                                          # writes design/prototype.html
```

Re-run it after every wireframe edit; never edit `prototype.html` by hand (the next run
overwrites it). The output is deterministic, so a diff of it shows exactly which screens changed.
It inlines `wireframe.css` and `ds.css` once, lists every route in a small screen index, and hides the annotation
apparatus (`wf-*` blocks, `table.bind`) behind a **Show bindings** toggle so a reviewer sees the
screen, and a builder can still see the checklist.

---

## Running Stage 3 in parallel (the default)

Stage 3 is documents that do not depend on each other once three things are fixed, so it fans
out. Measured 2026-10-28 on one project (2 modules, 8 screens, Sonnet, single runs): serial 13 min,
parallel 10 min, parallel with a shared brief 6 min; the parallel runs had **0** name mismatches
(the serial run dropped 3 entities from its ERD) and cost about 20% more. Both parallel runs also
**forgot whole artifacts** (process map, swimlanes): the lead split the work from memory. So:

1. **Lead fixes the shared facts first:** module boundaries, the canonical names (from the BRDs and
   `analysis/facts.lock.json`), the design tokens (`design/ds.css`), the screen briefs (Step 2c).
2. **Lead writes one brief**, `docs/progress/stage3-brief.md`: those facts, the screen list with its
   BRD use cases, and the **task list taken from `bin/lib/artifact-check.sh <project>`**: every
   `Artifact … stage 3` line not PRESENT is a task, with the skill section it names. Per task, the
   sections the output must hold (fit-gap columns, NFRs, roles and access) — not whole skill files.
3. **Fan out** one subagent per task group: 1–2 wireframes each; blueprint + fit-gap + ERD + NFRs;
   module definitions + module design; process model + swimlanes + process map. Every prompt opens
   with the same line ("Read docs/progress/stage3-brief.md first and follow it"), then its task, so
   the shared start is cached. Mechanical tasks (prototype assembly, renders, link checks) run on the
   cheap tier (`conversion-runbook.md` → Three tiers).
4. Subagents write their own files and reply in at most 5 lines. **The lead is the only writer of
   `PROJECT.md`**, checks every output against the brief, re-runs `artifact-check.sh` (0 stage-3
   lines PENDING), dispatches the Step 3d prototype LOOK, and then runs
   `bin/gate-check.sh <project> 3`: `Obligation prototype-look PASS` before the ✋ question.

## Step 3b: Scope Crosscheck — Every Wireframed Element Needs a Requirement

Wireframing invents structure the BRD never asked for — breadcrumbs, a back button, a filter chip, a "clear all" link. None of these are source *fields*, so they never earn a row in the binding-annotation table above, which means they never reach `iterative-build-loop.md`'s checklist either. The result ships as static chrome: it renders, but no microflow, datasource, or navigation action stands behind it — a breadcrumb with no trail logic, a button with no on-click.

Before moving to Step 4, walk each wireframe and list every interactive or structural element that has **no row** in its binding-annotation table. For each one, force an explicit call:

| Call | When | Action |
|---|---|---|
| **Cut it** | Out of scope, or a "nice to have" no use-case asked for | Remove from the wireframe — don't ship UI with nothing behind it |
| **Spec it** | In scope, just missed | Add a row/mini-spec: what generates it, what it does, what it calls. A breadcrumb needs its trail source and each crumb's nav target; a button needs the microflow it triggers |

Record the call — cut or spec'd — next to the element; a wireframe with unresolved chrome does not pass to the build loop. This is a cheap gate here versus a silent "why doesn't this button do anything" discovery mid-build.

### Step 3c: Click-through check (the mechanical half of 3b)

Record each call in the markup (`data-bind="<row>"` or `data-cut="<reason>"`, Step 3 convention 3),
re-assemble, and run:

```
node project-bin/check-prototype-links.js            # reads design/prototype.html
```

It parses the prototype statically (no browser needed) and prints one `route<TAB>kind<TAB>detail`
line per finding:

| Kind | Meaning | Fails? |
|---|---|---|
| `dead-link` | an `href="#/x"` whose route no screen has | yes |
| `orphan` | a screen no other screen links to (the default route is exempt) | yes |
| `unbound` | a button, link or submit with no `data-bind` matching a `table.bind` row and no `data-cut` | yes |
| `unbound-warning` | the same, on a screen with no `table.bind` at all (older wireframes) | no, warns |
| `duplicate-id` | an `id="..."` shared by more than one screen - the assembler scopes CSS per section but not `id`s or `<script>` bodies, so `getElementById` silently resolves to whichever screen is first in the document | yes |

Exit 0 clean, 1 findings, 2 nothing inspected. With `--brd <file-or-dir>` it also cross-checks the
routes the BRD's use cases walk against the screens (`brd-unknown-route`, `uncovered`); that half
belongs to `brd-validation.md` check 8. The judgement stays with Step 3b: the script finds
the control with nothing behind it, a person decides whether to cut it or spec it. A wireframe set
with failures here does not pass to the build loop.

### Step 3d: Prototype LOOK — the page the user clicks, at device widths

Owed before the Stage 3 sign-off question (`obligations.tsv` row `prototype-look`). Run by
review-agent, never by the agent that drew the design. A green Step 3c says the links work, not
that the page renders: a 15-screen prototype went to its product owner twice with every input
overflowing its card by 17–18 px at phone width, while each wireframe screenshot looked right (#632).

1. Re-assemble last; note the `sha256` that `assemble-prototype.js` prints.
2. Open `design/prototype.html` in a real browser, **Show bindings** off (the stakeholder view),
   and capture every screen at 390, 360, 320 and 1280 px; bindings on only to check bindings.
3. Count per screen, each with its denominator ("0 of 31 elements"): elements overflowing their
   card or frame; tap targets under 44 px; text under 11 px; text and non-text contrast pairs under
   4.5:1 and 3:1; overflow with the WCAG 1.4.12 text-spacing override applied; designer notes or
   rule codes (`BR-n`) showing as screen text.
4. Write `design/ui-reviews/prototype-look-<YYYY-MM-DD>.html`. First line: `N of M screen-widths
   captured` (M = screens × 4). Then `PROTOTYPE-SHA: <the sha256>` and one
   `PROOF-OF-LOOK: <route>@<width> = <screenshot path>` per screen-width (each file ≥ 10 KB).
5. **UX rubric:** score every screen against its brief in `design/screen-briefs.md` (no such file:
   against its BRD use case, and say so in the report). A screen passes only if all six hold:
   (a) the user's goal shows first; only the brief's primary action, if any, dominates
   (`module-review-look.md` rubric row 1); (b) page type matches the brief; (c) every state the brief
   lists is drawn; (d) sample data is realistic, as many rows as the brief says (no lorem, no
   `Item 1`); (e) where the brief says many records: search, filter or paging; (f) labels use the
   user's words, not field names. After the lines of item 4, add `RUBRIC: N of M screens pass` and,
   per failing screen, `RUBRIC-FAIL: <route> = <rows failed, short reason>`.

`gate-check.sh` reads PENDING until this report exists, and STALE once its hash is not the
current prototype's, so any re-assembly is looked at again. "0 found of N measured" is
a pass; a count with no denominator is not. A report with no `RUBRIC:` line only draws a WARN. The
`RUBRIC-FAIL` screens go into the Stage 3 ✋ question (`conversion-runbook.md`, Stage 3 Gate).

---

## Step 4: Tooling — Own HTML Leads

| Tool | Role | Use for |
|---|---|---|
| **Hand-written HTML/CSS in-repo** | Source of truth | The design system + all faithful wireframes. Versioned; the build loop checks against it. |
| **`design/prototype.html`** | Assembled, clickable | The stakeholder walkthrough of the flow before building. Generated from the same HTML by `assemble-prototype.js` (Step 3), never edited, never the spec. Publish it as a Claude Artifact when a reviewer cannot open a local file. |
| **Generative design tools** (Stitch / Figma AI / v0) | Narrow | *Only* tier-3 screens (new/improved features with no source screenshot). |

**Skip generative tools for faithful rebuilds.** They shine when you don't know what the UI should be; in a migration you do — the screenshots are ground truth, and any divergence a generator invents is rework that fights the faithful-rebuild goal.

---

## Step 5: Verify

- **Render every wireframe and look** (both themes).
- **Coverage check** each faithful wireframe against its source screenshot: every visible field/section present, right widget type, right state. Gaps become explicit sub-tasks — the same discipline as the build loop's Step 11, applied one stage earlier so the spec is complete before building.
- **Accessibility pass:** see `ui-preflight-pages.md` -> "Accessibility floor"; check it on the wireframe, not after the build.

---

## Step 5b: Build the StyleGallery Mendix Module

Once `ds.css` is stable and the SCSS port is complete, build the in-app StyleGallery module
that is the Mendix-rendered twin of `design-system.html`. See `learned-stylegallery.md` for the
full process: module setup, SCSS porting rules, MDL file numbering and exec order, static vs.
NPE-backed component decision, and the snippet-as-production-component pattern.

This step makes the design system testable inside the real Atlas cascade (catches issues the
standalone HTML cannot) and produces reusable snippets the build loop can call from production
pages directly.

### 5b is a GATE, not a step, and the difference is the whole point

A step is complete when the file is produced. A gate is complete when someone looked. **Producing
the gallery module and never opening it is the failure mode this rule exists for** — and it is not
hypothetical: on a 2026-08-26 field run the gallery module existed, contained exactly the three
components that turned out to be broken, passed every check, and was **in no navigation profile and
had no URL**. Unreachable in the running app. Loaded with the right ammunition, never fired. Wiring
it into navigation and opening it surfaced four real defects in one pass, three of which had already
survived a full module review.

The gate is all four, and 3 and 4 are the ones projects skip:

1. every token in `ds.css` has a matching class in the ported SCSS;
2. the gallery module builds with 0 CE errors;
3. the gallery home page is **in a navigation profile and granted to a role a demo user actually
   holds** — check with `SHOW MODULE ROLES IN <GalleryModule>`, because a security script that was
   drafted and never executed leaves every grant on the auto-created `.User` role (mxcli < v0.27) or,
   on v0.27+, on no role at all (mendixlabs/mxcli#1474), and then the
   first attempt to screenshot the gallery silently measures whatever the demo user lands on
   instead;
4. **someone opened it and wrote down what they saw.**

### Before you port a rule, check it can match Mendix's DOM

Tokens port; rules may not. Run `bin/check-design-portability.sh` (installed by
`sync-project.sh`) over `ds.css` before the SCSS port, not after. It checks three measured Mendix
DOM facts — rem against the app's real root font size, selectors naming HTML elements Mendix never
emits, and positional row selectors — and it exists because none of `mx check`, `mxcli check` or
`mxcli lint` can see a stylesheet at all. See `learned-stylegallery.md` → "The Mendix DOM contract"
for the facts behind each check.

**The property that makes this worth gating: a design-system defect is dormant until some widget
carries the class.** So the defects are all present from the first build and surface one at a time,
much later, as UI work attaches classes to pages. "The build is green and the pages look fine" is
not evidence that the design system is correct — it is evidence that it is not being exercised yet,
and it reads identically either way.

---

## Output of This Skill

```
design/
  brand.md                     ← brand decisions + deliberate inversions + Atlas variable mapping
  target-ui.md                 ← UX pattern inventory from client mockup → Atlas implications
  interaction-model.md         ← role homes, inboxes, one row per screen: how reached, page parameter, data view source (skills/interaction-model.md)
  screen-briefs.md             ← matrix, use-case trace and one brief per screen (skills/screen-brief.md)
  ds.css                       ← token + component CSS (linked by showcase + all wireframes)
  design-system.html           ← annotated showcase (links ds.css; not the token source)
  wireframes/
    wireframe.css              ← low-fi base, copied from the toolkit's templates/design/ (Step 3)
    <Screen>.html              ← one per surface, with wf-contract block, binding-annotation table, data-route, #/route links (the SOURCE)
  prototype.html               ← assembled by project-bin/assemble-prototype.js from wireframes/ + ds.css; clickable, never hand-edited
  screenshots/                 ← source screenshots copied in (tier-1 ground truth)

themesource/<gallery>/web/
  main.scss                    ← ds.css ported to SCSS (resets stripped, .row renamed) — the ONLY file the app compiles; a fix landed in ds.css alone ships nothing (learned-stylegallery.md)

mdlsource/gallery/
  00-module.mdl … 90-home.mdl ← StyleGallery in-app component module
```

---

## Handoff to the Build Loop

`iterative-build-loop.md` consumes this directly:
- **Step 3 (extract build checklist)** reads each wireframe's binding-annotation table.
- **Step 7 (build pages)** reproduces the wireframe with real bindings.
- **Step 11 (coverage check)** verifies the built page against the wireframe *and* the source screenshot.
- The **Atlas mapping table** drives the one-time theme generation, so pages inherit the brand instead of being individually styled.

---

## Anti-Patterns This Skill Prevents

- **Wireframes before a design system.** Produces inconsistent screens with no shared tokens; the Atlas theme becomes a per-page cleanup job.
- **Embedding tokens in `design-system.html` instead of a separate `ds.css`** → see `learned-stylegallery.md` § Anti-Patterns This Skill Prevents.
- **Skipping `brand.md` and `target-ui.md`.** Design decisions end up undocumented; deliberate inversions (primary/CTA swap) look like mistakes to future maintainers.
- **Hand-picking chart/KPI colors.** Bypasses the `dataviz` validator — ship colorblind-unsafe data. Use the validated palette.
- **Generative design for screens that have a source screenshot.** Invents divergence you then correct back toward the source.
- **Treating the design as a throwaway mockup.** It's the spec the coverage check depends on — version it in-repo, don't paste it into a chat and lose it.
- **Building the wireframe as a page count of routes.** Misses the dialogs/popups that are most of the real UI surface.
- **Skipping the Step 3b scope crosscheck.** Wireframe-invented chrome (breadcrumbs, extra buttons, filter chips) ships with no requirement behind it — it renders but has no logic, and the gap surfaces mid-build instead of at spec time.
- **Skipping the StyleGallery module.** Design system tokens go untested against the real Atlas cascade; no reusable snippet kit for the build loop.
- **Building the StyleGallery and leaving it unreachable.** Strictly worse than skipping it: the artifact exists, so every checklist ticks, and the instrument that would have caught the defects is the thing nobody opened. See Step 5b's gate, items 3 and 4.
- **Authoring `ds.css` in `rem`.** Atlas Core sets `html { font-size: 10px }`, so every `rem` renders at **62.5%** of a 16px-root design — a `1.6rem` KPI value paints at 16px, a `.75rem` badge at 7.5px. Nothing warns. Author component sizes in `px`; the app has one target platform whose root is fixed by a framework the project does not control, so the indirection buys nothing and hides a 1.6x error.
