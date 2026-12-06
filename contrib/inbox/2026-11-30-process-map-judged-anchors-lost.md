# process-map `anchor --json` rewrites the anchors file; judged entries are lost when chained

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** bug (skill and script disagree) + learning
**Field evidence:** one app, 2026-11-23: `anchor --json > skel.json`, an edit of `question-anchors.json` and `anchor` on one shell line left `"anchors": []` and `carried over: 0 judged`; split into separate, confirmed steps it gave `6 judged, 0 unanchored`.
**Proposed target:** `skills/process-map.md` → "Step 3: Anchor every question and assumption" (after "Judged entries go into the `anchors` array…", :128-130) and the `--json` description at :103; a bug note for `project-bin/process-map.js`.

---

## The cause, from reading the script

The field run's hypothesis was that `anchor --json` rewrote the anchors file after the edit. The
code confirms it: `project-bin/process-map.js:628` writes the anchors file on every `anchor` run,
`--json` included, while `skills/process-map.md:103` says only "pure JSON on stdout". So the
skeleton call, if it runs after a hand edit, overwrites the judged entries. Not yet run as a
hash-before/hash-after probe; that is one command on a scratch project if a maintainer wants it.

## What changes

1. **Script or skill, owner's call.** Either `anchor --json` stops writing the file, or
   `process-map.md:103` says it does.
2. **Skill, either way:**

```diff
 Judged entries go into the `anchors` array of the anchors file, next to the derived ones. The skeletons from `anchor --json` already carry `anchoredBy: "judged"` and empty `targets`: fill `targets` and `basis` in place and keep `id`, `kind` and `fingerprint` (`text` can go).
+
+Write the judged entries in a command of their own, after the last `anchor --json`, confirm they
+landed (`grep -c '"judged"' design/question-anchors.json` counts them), and only then run
+`anchor`. Its `carried over: N judged` line must show the same N; `carried over: 0 judged` after
+you wrote entries means they were lost: write them again before going on.
```

## Field evidence

App A, 2026-11-23:

- `anchor --json > skel.json`, a node script editing `question-anchors.json`, and the following
  `anchor`, all on one shell line → the file held `"anchors": []` and `anchor` printed
  `carried over: 0 judged`.
- Entries written in one command, confirmed with `grep -c judged`, then `anchor` on its own →
  `6 judged, 0 unanchored`, exit 0.

## The bad output it prevents

Judged placements that silently vanish, so a reviewer sees questions back on "unanchored" (or a
map built with fewer placements than were judged) after the work was done.
