# process-map.js runs on a plan with no BRDs — say so in process-map.md

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** learning
**Field evidence:** one CI run, an existing-app change plan with no BRDs: `process-map.js validate|anchor|build` with `questions` pointing at a plain `{questions:[…]}` file gave 0 errors; after filling the `anchor --json` skeletons, `anchor` exited 0.
**Proposed target:** `skills/process-map.md` (the `**Upstream:**` line, :6, and the `anchor` section).

---

## What changes

`process-map.md` says it applies to existing-app change, but lists BRDs as a mandatory upstream
(:6, `useCases`, `openQuestions`, `pages`). An existing-app change (`existing-app-change.md`) often
has no BRDs. One field run shows the script works without them, given a questions file. Every
item then needs a judged anchor, because nothing can be derived.

```diff
-**Upstream:** BRDs (Stage 2, mandatory: `useCases`, `openQuestions`, `pages`); `design/wireframes/*.html` (`design-artifacts.md` Step 3, mandatory at Stage 3); the `PROJECT.md` decisions table (every checkpoint); optionally a consolidated questions file the project already keeps.
+**Upstream:** BRDs (Stage 2: `useCases`, `openQuestions`, `pages`) — or, in an existing-app change with no BRDs, a consolidated questions file alone (`questions` pointing at `{ "questions": [...] }`, no `useCases` on any step); `design/wireframes/*.html` (`design-artifacts.md` Step 3, mandatory at Stage 3); the `PROJECT.md` decisions table (every checkpoint).
```

And under the `anchor` commands:

```diff
+**No BRDs.** Nothing can be derived, so every item needs a judged entry: run `anchor --json`, fill `targets` and `basis` in each skeleton, put them in the anchors file and re-run `anchor` until it exits 0.
```

(See also the sibling inbox item `2026-11-30-process-map-judged-anchors-lost.md`: `anchor --json`
writes the anchors file, so fill the skeletons after the last `--json` call.)

## Field evidence

One CI run, App A, an existing-app change plan, toolkit `project-bin/process-map.js`:
`node $MXTK_ROOT/project-bin/process-map.js validate|anchor|build --model docs/plan/process-model.json`
with `questions` pointing at a plain `{questions:[…]}` file and no `useCases` gave 0 errors.
`anchor --json` printed ready-made skeletons; after filling `targets`/`basis`, `anchor` exited 0.

Not covered: the Step 5 screenshot check could not run (no Chrome/Chromium in that CI image — an
environment limitation, not a script defect), so the rendered map was not looked at.
