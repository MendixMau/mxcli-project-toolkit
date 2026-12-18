# `existing-app-change.md` Stage 0a/0b assume an interactive session

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** learning (stale skill text)
**Field evidence:** one app, one CI run, 2026-11-13 (mxcli and Mendix versions not recorded): `init-project.sh` with no TTY added `sources/` to `.gitignore`, and `bin/app-facts.sh` took 122 s (measured with `time`), against the skill's "about a minute".
**Proposed target:** `skills/existing-app-change.md` (:80 Stage 0a cost line, :105 Stage 0b question 2); the same `sources/` sentence in `bin/lib/intake-template.sh` (:85), kept byte-identical to what `bin/init-project.sh` writes.

---

## What changes

1. **Stage 0b Q2 — `sources/` is gitignored by default.** The skill says to drop tickets and
   specs in `sources/` (:105, and `bin/lib/intake-template.sh` :85), but neither says that
   `bin/init-project.sh` with no TTY (every CI or other unattended run) appends `sources/` to `.gitignore`
   (`# Legacy source drop — see sources/README.md`, `bin/init-project.sh` :572). When the next run
   starts only from the pushed branch, a ticket put there is lost. Tell the agent where input
   documents go when they must survive the session.
2. **Stage 0a — "about a minute" is one data point.** A second field run took twice that. A CI
   job or tool call with a 1–2 minute timeout kills `app-facts.sh` mid-describe. Give both data
   points and a timeout.

```diff
--- a/skills/existing-app-change.md
+++ b/skills/existing-app-change.md
@@
-**Stage 0a — the map, not asked for, just run.** It is read-only and costs about a minute (field
-run, 2026-09-22: 28 modules, 213 loop microflows, 76 s), so asking "shall I analyse the app?" is a
-question with one sane answer. Run it right after intake, per `app-analysis.md` Procedure:
+**Stage 0a — the map, not asked for, just run.** It is read-only and costs one to two minutes on a
+mid-size app (field runs: 28 modules, 213 loop microflows, 76 s; 54 modules, 1,611 microflows of
+which 319 with loops, 4 workers, 122 s), so asking "shall I analyse the app?" is a question with
+one sane answer. Cost follows the loop-microflow count; give the command a timeout of at least
+5 minutes in a CI job or tool call. Run it right after intake, per `app-analysis.md` Procedure:
@@
 2. **Do you have input documents?** User stories, tickets, a spec — drop them in `sources/` and say
    so; "none, the app plus my description" is a fine answer.
+   `sources/` is gitignored unless the project chose `--track-sources`. In a CI or other unattended run,
+   or any session whose successor starts from the pushed branch, put the ticket text in a
+   committed file instead (e.g. under `docs/progress/`) and name it in `PROJECT.md`.
```

## Field evidence

App A, CI run, 2026-11-13:

- `sources/` ignore: `git diff .gitignore` on the task branch showed the `sources/` line added by
  `init-project.sh`. The agent's workaround was a committed `docs/progress/agent-task.md`.
- Timing, measured with `time`: `bin/app-facts.sh` exit 0 in 122 s. Catalog 19 s; describing 319
  loop microflows with 4 workers 93 s; 1 describe failed; 18 microflows had nested loops the
  catalog undercounts (`catalog_undercount`, already documented in `skills/app-analysis.md`). The
  mxcli and Mendix versions were not recorded on that run.

`skills/cloud-dev-environment.md` step 5 already makes the same point for legacy source in a cloud
container; it is routed at Stage P of a migration, so an existing-app change never reads it.

## The bad output it prevents

- A second CI run that starts from the branch with no ticket text and either blocks or rebuilds
  the requirement from the ticket title.
- A Stage 0a map killed by a short timeout, leaving partial `analysis/app-facts/` that a later
  step reads as complete.
