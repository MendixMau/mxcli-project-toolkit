<!-- Thanks for feeding the toolkit. Pick your lane, delete the other section. -->

## Inbox lane (`contrib/inbox/` files only)

Nothing to fill in — the field-evidence line inside the file is the whole bar.

- [ ] No client data: no client/vendor/person names, codenames, internal hosts, real local paths

## Direct lane (changes to `skills/`, `bug-logs/`, `bin/`, `project-bin/`, `project-tests/`, pipelines)

**What changed and why (one paragraph):**

**Impact** — all five rows, every Direct-lane PR. "none" or "NOT RUN: <reason>" is legal; a blank row is
not. Reviewers check each row against the diff (`docs/RELEASE-PROCESS.md` §4a).

| Row | Answer |
|---|---|
| **Process** — human steps or gates added/removed; does anything new block; new stage artifacts | |
| **Dependencies** — shared files touched (`_common.sh`, `exec.sh`, `skill-routing.tsv`, …); order vs other open PRs; new tools/platform assumptions; new artifact reads + their producer | |
| **Context cost** — always-loaded words per role at the affected stage(s), base → head, and baseline total vs 80,000, pasted from `bin/render-routing.sh --check` on both — or "none: no routed or always-loaded file touched" | |
| **Behaviour** — A/B result for agent-read text (`process/preflight-skill-baseline-2026-08-31.md`), or "NOT RUN: <why>", or "n/a: scripts only" (process docs that review agents read are agent-read text) | |
| **Runtime** — seconds/resources added or saved per exec, gate or check: measured, or "n/a". Any PR that adds or widens a check, gate, obligation or test step also writes `Time cost: <per exec/row/module/stage/project/none> · <measured s> on <machine> · can force rework: y/n · offset: <what it removes or cheapens, or "maintainer OK">` (`docs/RELEASE-PROCESS.md` §4a, Per-row budget) | |

**Field evidence** — which real project this ran against / was observed in, and what it measured
or fixed there (CLAUDE.md → "Shipping an instrument", rule 4; required for any instrument change):

- [ ] No client data anywhere in the diff
- [ ] Size cap: ≤ 10 files changed, ≤ 400 lines changed (excluding fixtures, captures, CHANGELOG.md) — or split/stack per `docs/RELEASE-PROCESS.md` §4
- [ ] Test tier reached: state which of T0–T3 (`docs/RELEASE-PROCESS.md` §3) this change was verified at, and how
- [ ] For a new/changed instrument: golden input captured (not hand-written), both layouts
      (single-tree and `.mpr`-under-`app/`), both platforms (macOS + Git Bash/Windows) considered
- [ ] For a new skill: routing row added (`bin/lib/skill-routing.tsv` + `bin/render-routing.sh`)
- [ ] `CHANGELOG.md` line appended in this PR, crediting the source project, never a person's name (CI-checked)
- [ ] New bug entries headed `## BUG-DRAFT-<slug>:` — numbers are assigned at merge; a number
      already taken on `master` fails CI (`bin/check-pr-discipline.sh`)
