# Look-review file — the format `bin/ready.sh` reads before READY

**Applies to:** any project with `Interview mode: auto`, at READY.
**Purpose:** the file format of `docs/progress/look-reviews/look-review-<Module>.md`, the independent look
`bin/ready.sh` requires before READY under `Interview mode: auto`. Moved verbatim from `dispatching.md` §
"Independent look before READY" (2026-12-22, baseline trim #879); the rule — a fresh reviewer that did not
build the pages, a brief of screenshot/target pairs only, a page below 4 or rebuilt after review blocks READY —
stays there.

**When to read it:** you are briefing the independent look reviewer, or you are that reviewer writing the file.

---

## Format

The reviewer writes `Reviewer:` and `Builder:` (different names),
`Reviewed: <UTC ISO time>`, then a table `| Page | Screenshot | Target | Score | Note |`, one row
per page, Score 1–5 against the target.

A file whose `Reviewer:` and `Builder:` are missing or equal is ignored. `ready.sh` finds the columns by their
header names; the page cell is the first column, written `Module.Page`.

## The paragraph as it stood in `dispatching.md`

**Independent look before READY (unattended).** Under `Interview mode: auto`, `bin/ready.sh`
refuses READY without `docs/progress/look-reviews/look-review-<Module>.md` from an agent that did
not build the pages. Dispatch a fresh reviewer, never the builder resumed. Its brief carries only
pairs: each page's screenshot and its target (wireframe, or the mapped prototype screen), never the
builder's verdict, notes or fidelity score. It writes `Reviewer:` and `Builder:` (different names),
`Reviewed: <UTC ISO time>`, then a table `| Page | Screenshot | Target | Score | Note |`, one row
per page, Score 1–5 against the target. A page below 4, or rebuilt after its review, blocks READY.
Failure this prevents (field run, 2026-11): every look was the builder judging its own screens.
