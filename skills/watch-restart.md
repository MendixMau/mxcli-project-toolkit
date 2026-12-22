# Watch vs restart — what `mxcli run --local --watch` picks up, and how to restart

**Applies to:** any mxcli project that keeps `mxcli run --local --watch` (or a Docker-hosted app) running beside the build.
**Purpose:** the lookup behind `bin/exec.sh`'s `→ Watch:` line — which changes watch hot-applies and which need a
restart, the symptoms of a stale runtime that look like defects, and how `./bin/app-restart.sh` restarts only your
own app. Moved verbatim from `ui-loop.md` § "What watch picks up" (2026-12-22, baseline trim #879); the rules stay
stated there in short form, and `ui-loop.md` keeps the heading that `exec.sh` and `app-restart.sh` cite.

**When to read it:** `bin/exec.sh` printed `→ Watch: restart needed` or `unknown — restart if behaviour looks stale`,
or the running app shows something that looks like a defect right after an exec.

---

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

## How `test-stack-up.sh` recognises the watch loop

_Moved from `ui-loop.md` § "What the loop costs — measured"._

`test-stack-up.sh` recognises the watch loop as this project's app: `mxcli run --local` (v0.24+)
writes `.mxcli/run-local.json` beside the `.mpr` while it serves, and a live pid there plus a
Mendix answer on its port publishes `APP_OWNERSHIP=verified`, `APP_SOURCE=run-local`, so the e2e
config tests it without `ALLOW_UNVERIFIED_APP=1`. It never reloads or restarts that loop. Started
without `--watch`, a model edited since boot is reported stale with the restart to run.
