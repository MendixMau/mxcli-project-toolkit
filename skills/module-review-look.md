# module-review LOOK — §4d–4f: does it look right, is the component reused, was it what was asked

**Applies to:** every module, at `module-review.md` stage 4 (the LOOK), for whoever performs the LOOK.
**Purpose:** stage 4's judgement checks 4d–4f, moved verbatim out of `module-review.md` (2026-12-22, baseline
trim #879) so the test role, which never performs them, stops loading them. The section numbers are kept:
every citation of `module-review.md` §4d / §4e / §4f means these sections. Read them in order after §4a–4c
of `module-review.md`; the "Degrade to judgement" table there still applies to every row here.

---

### 4d. Does it look right, and does it match our design?

Class correctness, a11y, structure and overflow are 4b's job — do not re-check them by eye. What
remains is the judgement a diff cannot make.

**Every page gets a written visual verdict. Which yardstick you use depends on what exists — but
"no wireframe" is never an answer, and neither is "looked fine".** The three yardsticks, most
authoritative first; use the best one available and *say which one you used*:

| Available | Assess against | Verdict must state |
|---|---|---|
| A wireframe for this page | the wireframe — the design that was agreed | `vs wireframe` + the divergences |
| No wireframe, a design system exists | the design system, plus §4c's intent questions | `vs design system` + what had no spec |
| Neither | **design judgement, unaided — see the rubric below** | `unaided judgement` + the rubric rows that failed |

**1 — Against the wireframe, when one exists.** Serve the design folder (`python3 -m http.server`
if `file://` is blocked) and screenshot side by side. Compare **structure and intent**: is a
region missing, is the hierarchy inverted, did an affordance the wireframe implied never get
built. *A page can have a perfect class sweep and still be the wrong page.* Divergence is not
automatically a defect — a deliberate improvement is fine — but it is always a **finding to
state**, so someone can confirm it was deliberate.

**2 — Against the design system, always**, including on pages that have a wireframe. A page built
from no design input at all (common with native Mendix Workflow UI, which arrives unstyled) is a
finding in its own right, not an absence of one.

**3 — Unaided design judgement, when there is neither.** This is the case the loop kept treating
as an exemption, and it is not one: a user looking at that page has no wireframe either. Run these
nine rows per page and write a one-line verdict for each. They are ordinary interface-quality
questions — nothing here needs a spec to answer:

| # | Ask | A finding looks like |
|---|---|---|
| 1 | **Is there one clear primary action, and is it the visually dominant one?** | three equally-weighted buttons; the destructive action styled like the primary |
| 2 | **Is the vertical rhythm consistent** — do like elements share spacing, do sections separate? Judge against `design-spacing.md` §2's scale, measured from the screenshot: 0px between two sections is always a finding; same-level boundaries at different gaps is a finding | one card 8px from its heading and the next 40px; a wall with no grouping; a new section starting flush against the previous one |
| 3 | **Is alignment intentional?** Does anything sit on an axis nothing else shares? | a stray right-aligned field in a left-aligned form; ragged column starts |
| 4 | **Is the type hierarchy legible at a glance** — heading, label and body distinguishable without reading? | everything at one size and weight; a label heavier than its heading |
| 5 | **Does the page use the width it has?** | a 300px form stranded in a 1600px viewport; a grid squeezed into a third of the page |
| 6 | **Is anything unfinished on show?** | placeholder text, `New Page`, `Untitled`, a lorem string, a default Atlas icon standing in |
| 7 | **Would you put this in front of the customer tomorrow?** If no, say the reason in one sentence. | "the header and the grid look like they came from two different apps" |
| 8 | **Is the page shell right — nav chrome, breadcrumb, page title/H1, top padding — not just the content region?** Against the wireframe's shell when one exists; unaided otherwise. The scaffold every full page owes is `design-spacing.md` §3 — a page without it is a finding regardless of yardstick. | no page title where the wireframe has an H1; an un-skinned default nav bar; content starting flush under the breadcrumb; a sidebar design shipped as a top-bar app with nobody deciding that; **the navigation profile's own items — bare text labels where the design calls for icons, wrong order, no grouping.** The menu is chrome on every screen and belongs to no page, so a page-by-page review never reaches it: judge it once, explicitly, on the first screen you open. Menu-item icons are scriptable in MDL (`ICON Module.Collection.Name`) — see `learned-sidebar-collapse-icons.md` before concluding otherwise |
| 9 | **Is every field the design names actually present and populated?** Count fields against the wireframe/spec — a missing field is not a spacing quirk. | "Product number" in the wireframe, absent on the page; a grid cell blank where data must exist |

Rows 1–6 are specific enough to be arguable, which is the point. **Row 7 is the one that must not
be softened** — a reviewer who would not show the page but reports no P1 has recorded a false
green in the only place that mattered. If the answer is no, that is at minimum a P2 with the
sentence attached.

**Row 1 is a visual verdict only — it must never claim the button *works*.** Whether the primary
action responds to a click is stage 3's wiring sweep (`wiring-sweep.md`), which clicks every
interactive element and fails one that is present but covered by an overlay; a LOOK verdict citing
row 1 as proof of clickability is the CSS-declaration fallacy in pointer form. Measured
consequence (2026-08-23, sibling project): a decorative full-bleed `.card-hero::after` without
`pointer-events: none` sat over the card's real buttons — every screenshot review passed; only
clicking found them dead.

**Rows 8–9 run on every page, whichever yardstick applies** — a page once passed with no title
and a field missing (2026-08-22; `process/baseline-incident-history.md` § UI7).

**The pixel rule: a visual verdict cites what the screenshot shows, never what the CSS declares.**
The 2026-08-22 escape was written as *"fields render in a clean 4-column grid
(`grid-template-columns: repeat(4,1fr)`) matching the wireframe"* — the property existed, the
render was ragged, a field was missing, and the claim was false. `getComputedStyle` is for
root-causing a symptom your eye already found (next bullet); it is never itself evidence that a
page looks right. If a verdict's evidence is a CSS property and not a described screenshot, the
page has not been looked at.

- **Root-cause every visual symptom.** Misaligned, floating, oddly spaced → inspect
  `getComputedStyle` and `getBoundingClientRect()` on the container *and its children*. Mendix
  native widgets wrap content in fixed structural children (gallery →
  `.widget-gallery-top-bar` / `-content` / `-footer`). A custom grid/flex class on the wrong DOM
  level is the common, easy-to-miss cause. See `learned-stylegallery.md`.
- **Measure text alignment on the glyphs, not the element boxes.** Box centres cannot see text
  offset inside a box: a breadcrumb link with a 44px touch target and its plain-text neighbour
  both centred at y=91 ("aligned") while the link's text sat 12px high. Read the text node's own
  box: `const r = document.createRange(); r.selectNodeContents(el); r.getBoundingClientRect()`.
  Glyph centres read 79 vs 91 before the fix and 79/79 after (a card-disbursement
  requirements-driven build, 2026-09-25).
- **Capture below the fold.** Atlas often scrolls `.mx-scrollcontainer-center`, not
  `document.body` — find where `scrollHeight > clientHeight` and scroll that.

### 4e. Is the built component reused, or reimplemented?

Visit the StyleGallery home page. For every component there — badges, steppers, cards,
empty-states, KPI tiles — that is **not** applied to the page you just reviewed, even where the
page uses a plain equivalent, record a reuse gap citing the exact gallery section. A plain-text
status column next to a built badge component passes every mechanical check and is still wrong.

The same question for Marketplace components: open the module's Java actions and REST calls.
Each one doing what a `marketplace-catalogue.md` entry covers (an LLM call, SSO, PDF, Excel,
encryption) needs a fit-gap row that buys it or says why not. What lint cannot see:
`marketplace-catalogue.md` § Reviewing a built module.

### 4f. Cross-check against what was actually asked for (high value, optional)

Spawn `ba-agent` in the background while you review, to report with intended-vs-built citations:
use-cases with no built page or microflow; wireframes with no matching page; `roles` intent vs the
real security matrix; documented fit-gap items never addressed; and **every CONFIRMED decision vs
whether it was actually built** — a confirmed decision silently not executed is a BLOCKS finding
(`conversion-runbook.md` Stage-4 reconciliation).
